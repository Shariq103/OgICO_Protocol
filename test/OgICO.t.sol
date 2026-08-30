// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {OgToken} from "../src/OgToken.sol";
import {OgICO} from "../src/OgICO.sol";
import {MockV3Aggregator} from "./mocks/MockV3Aggregator.sol";

contract OgICOTest is Test {
    OgICO public ogICO;
    OgToken public ogToken;
    MockV3Aggregator public priceFeed;

    address public user1 = makeAddr("user1");
    address public user2 = makeAddr("user2");
    address public owner = address(this); // this contract deploys ogICO so it is the owner

    uint256 public constant INITIAL_SUPPLY = 100000 * 1e18;
    uint256 public startTime;
    uint256 public endTime;
    uint256 public hardCap;
    uint256 public softCap;

    // copy of OgICO's private constants, cannot read them directly
    uint256 internal constant MAX_PURCHASE = 10000 * 1e18;
    uint256 internal constant MIN_PURCHASE = 10 * 1e18;
    uint256 internal constant CLIFF_DURATION = 90 days;
    uint256 internal constant VESTING_INTERVAL = 90 days;
    uint256 internal constant MAX_ALLOWED_HARD_CAP = 100000 * 1e18;

    // deploy fresh ICO before each test and fund it
    function setUp() public {
        ogToken = new OgToken(INITIAL_SUPPLY);
        priceFeed = new MockV3Aggregator(8, 2000e8); // $2000 per ETH

        startTime = block.timestamp + 1000;
        endTime = startTime + 7 days;

        // 5 buyers at MAX_PURCHASE hits soft cap, 10 buyers hits hard cap
        hardCap = 100000 * 1e18;
        softCap = 50000 * 1e18; // 50% of hardCap

        ogICO = new OgICO(address(ogToken), address(priceFeed), startTime, endTime, hardCap, softCap);

        ogToken.transfer(address(ogICO), INITIAL_SUPPLY);
    }

    // needed so this contract can receive ETH from withdrawFunds()
    receive() external payable {}

    /*//////////////////////////////////////////////////////////////
                        HELPER FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    // moves time to after the ICO ends
    function warpToAfterICO() internal {
        vm.warp(endTime + 1 days);
    }

    // makes `count` buyers each buy the max amount
    function _buyMaxFromNBuyers(uint256 count, uint256 addressOffset) internal {
        uint256 ethRequired = ogICO.getEthCostForTokens(MAX_PURCHASE);
        for (uint256 i = 1; i <= count; i++) {
            address buyer = address(uint160(i + addressOffset));
            vm.deal(buyer, ethRequired);
            vm.prank(buyer);
            ogICO.buyTokens{value: ethRequired}();
        }
    }

    // 5 buyers hits soft cap exactly
    function _meetSoftCap(uint256 addressOffset) internal {
        _buyMaxFromNBuyers(5, addressOffset);
    }

    // 10 buyers fills hard cap exactly
    function _fillHardCap(uint256 addressOffset) internal {
        _buyMaxFromNBuyers(10, addressOffset);
    }

    /*//////////////////////////////////////////////////////////////
                            CONSTRUCTOR TESTS
    //////////////////////////////////////////////////////////////*/

    function testConstructorRevertsIfStartTimeAfterEndTime() public {
        vm.expectRevert(OgICO.OgICO__StartTimeMustBeBeforeEndTime.selector);
        new OgICO(address(ogToken), address(priceFeed), endTime, startTime, hardCap, softCap);
    }

    function testConstructorRevertsIfHardCapZero() public {
        vm.expectRevert(OgICO.OgICO__HardCapMustBeGreaterThanZero.selector);
        new OgICO(address(ogToken), address(priceFeed), startTime, endTime, 0, softCap);
    }

    function testConstructorRevertsIfHardCapExceedsMax() public {
        vm.expectRevert(OgICO.OgICO__HardCapExceedsMaximumLimit.selector);
        new OgICO(address(ogToken), address(priceFeed), startTime, endTime, MAX_ALLOWED_HARD_CAP + 1 * 1e18, softCap);
    }

    function testConstructorRevertsIfSoftCapTooLow() public {
        // 10,000 is below 50% of a 60,000 hard cap
        vm.expectRevert(OgICO.OgICO__SoftCapMustBeAtLeast50PercentOfHardCap.selector);
        new OgICO(address(ogToken), address(priceFeed), startTime, endTime, hardCap, 10_000 * 1e18);
    }

    /*//////////////////////////////////////////////////////////////
                    1. PAUSE / UNPAUSE
    //////////////////////////////////////////////////////////////*/

    function testPauseSuccess() public {
        vm.expectEmit(true, true, true, true);
        emit OgICO.ICOPaused(owner);

        vm.prank(owner);
        ogICO.pause();
        assertTrue(ogICO.paused());
    }

    function testPauseRevertsIfNotOwner() public {
        vm.prank(user1);
        vm.expectRevert();
        ogICO.pause();
    }

    function testUnpauseSuccess() public {
        vm.startPrank(owner);
        ogICO.pause();
        assertTrue(ogICO.paused());

        vm.expectEmit(true, true, true, true);
        emit OgICO.ICOUnpaused(owner);

        ogICO.unpause();
        assertFalse(ogICO.paused());
        vm.stopPrank();
    }

    function testUnpauseRevertsIfNotOwner() public {
        vm.prank(owner);
        ogICO.pause();

        vm.prank(user1);
        vm.expectRevert();
        ogICO.unpause();
    }

    /*//////////////////////////////////////////////////////////////
                        2. DEPOSIT TOKENS
    //////////////////////////////////////////////////////////////*/

    function testFuzz_DepositTokensSuccess(uint256 depositAmount) public {
        depositAmount = bound(depositAmount, 50000 * 1e18, 100000 * 1e18);

        // owner balance was moved to ICO in setUp, top it back up
        deal(address(ogToken), owner, depositAmount);

        uint256 ownerBalanceBefore = ogToken.balanceOf(owner);
        uint256 icoBalanceBefore = ogToken.balanceOf(address(ogICO));

        vm.startPrank(owner);
        ogToken.approve(address(ogICO), depositAmount);
        ogICO.depositTokens(depositAmount);
        vm.stopPrank();

        assertEq(ogToken.balanceOf(owner), ownerBalanceBefore - depositAmount);
        assertEq(ogToken.balanceOf(address(ogICO)), icoBalanceBefore + depositAmount);
        assertEq(ogToken.allowance(owner, address(ogICO)), 0);
    }

    function testDepositTokensRevertsIfNotOwner() public {
        uint256 depositAmount = 1000 * 1e18;
        deal(address(ogToken), owner, depositAmount);

        vm.prank(owner);
        ogToken.approve(address(ogICO), depositAmount);

        vm.prank(user1);
        vm.expectRevert();
        ogICO.depositTokens(depositAmount);
    }

    function testDepositTokensRevertsIfZero() public {
        vm.prank(owner);
        vm.expectRevert(OgICO.OgICO__AmountMustBeGreaterThanZero.selector);
        ogICO.depositTokens(0);
    }

    function testDepositTokensEmitsEvent() public {
        uint256 depositAmount = 1000 * 1e18;
        deal(address(ogToken), owner, depositAmount);

        vm.startPrank(owner);
        ogToken.approve(address(ogICO), depositAmount);

        vm.expectEmit(true, true, true, true);
        emit OgICO.TokensDeposited(owner, depositAmount);

        ogICO.depositTokens(depositAmount);
        vm.stopPrank();
    }

    function testDepositTokensRevertsIfInsufficientAllowance() public {
        uint256 depositAmount = 1000 * 1e18;
        deal(address(ogToken), owner, depositAmount);

        vm.startPrank(owner);
        ogToken.approve(address(ogICO), depositAmount - 1);

        vm.expectRevert();
        ogICO.depositTokens(depositAmount);
        vm.stopPrank();
    }

    function testDepositTokensRevertsIfInsufficientBalance() public {
        uint256 depositAmount = 1000 * 1e18;

        // owner balance is 0 here, setUp already moved everything to ICO
        deal(address(ogToken), owner, 0);

        vm.startPrank(owner);
        ogToken.approve(address(ogICO), depositAmount);

        vm.expectRevert();
        ogICO.depositTokens(depositAmount);
        vm.stopPrank();
    }

    /*//////////////////////////////////////////////////////////////
                3. WITHDRAW UNSOLD TOKENS
    //////////////////////////////////////////////////////////////*/

    // owner can only pull the unsold part. tokens already sold to buyers but not
    // claimed yet must stay in the contract for them
    function testWithdrawUnsoldTokensSuccess() public {
        vm.warp(startTime);
        _meetSoftCap(100); // 30,000 tokens sold, nothing claimed yet
        warpToAfterICO();

        uint256 preOwnerBalance = ogToken.balanceOf(owner);
        uint256 contractBalanceBefore = ogToken.balanceOf(address(ogICO));

        uint256 reservedForClaims = ogICO.getTotalTokensSold();
        uint256 expectedWithdrawable = contractBalanceBefore - reservedForClaims;

        vm.prank(owner);
        ogICO.withdrawUnsoldTokens();

        assertEq(ogToken.balanceOf(owner), preOwnerBalance + expectedWithdrawable);
        // buyer allocation should still be sitting in the contract
        assertEq(ogToken.balanceOf(address(ogICO)), reservedForClaims);
    }

    function testWithdrawUnsoldTokensEmitsEvent() public {
        vm.warp(startTime);
        _meetSoftCap(200);
        warpToAfterICO();

        uint256 contractBalance = ogToken.balanceOf(address(ogICO));
        uint256 reservedForClaims = ogICO.getTotalTokensSold();
        uint256 expectedWithdrawable = contractBalance - reservedForClaims;

        vm.expectEmit(true, true, true, true);
        emit OgICO.UnsoldTokensWithdrawn(owner, expectedWithdrawable);

        vm.prank(owner);
        ogICO.withdrawUnsoldTokens();
    }

    // buyer should still be able to claim full allocation after owner withdraws unsold tokens
    function testWithdrawUnsoldTokensPreservesBuyerAllocation() public {
        vm.warp(startTime);
        _meetSoftCap(600);
        warpToAfterICO();

        vm.prank(owner);
        ogICO.withdrawUnsoldTokens();

        vm.warp(endTime + CLIFF_DURATION + (10 * VESTING_INTERVAL));

        address buyer = address(uint160(1 + 600));
        vm.prank(buyer);
        ogICO.claimTokens(); // should not revert

        assertEq(ogToken.balanceOf(buyer), MAX_PURCHASE);
    }

    function testWithdrawUnsoldTokensRevertsIfSoftCapNotMet() public {
        warpToAfterICO();

        vm.prank(owner);
        vm.expectRevert(OgICO.OgICO__ICOStillActiveOrFailed.selector);
        ogICO.withdrawUnsoldTokens();
    }

    function testWithdrawUnsoldTokensRevertsIfStillActive() public {
        vm.warp(startTime);
        _meetSoftCap(300);

        vm.prank(owner);
        vm.expectRevert(OgICO.OgICO__ICOStillActiveOrFailed.selector);
        ogICO.withdrawUnsoldTokens();
    }

    function testWithdrawUnsoldTokensRevertsIfNotOwner() public {
        warpToAfterICO();

        vm.prank(user1);
        vm.expectRevert();
        ogICO.withdrawUnsoldTokens();
    }

    function testWithdrawUnsoldTokensRevertsIfNoBalance() public {
        OgToken freshToken = new OgToken(INITIAL_SUPPLY);
        MockV3Aggregator freshFeed = new MockV3Aggregator(8, 2000e8);
        OgICO freshICO = new OgICO(address(freshToken), address(freshFeed), startTime, endTime, hardCap, softCap);

        freshToken.transfer(address(freshICO), 50_000 * 1e18);

        vm.warp(startTime);
        uint256 ethRequired = freshICO.getEthCostForTokens(MAX_PURCHASE);
        address[5] memory buyers;
        for (uint256 i = 1; i <= 5; i++) {
            buyers[i - 1] = address(uint160(i + 600));
            vm.deal(buyers[i - 1], ethRequired);
            vm.prank(buyers[i - 1]);
            freshICO.buyTokens{value: ethRequired}();
        }

        // move past every vesting step so everyone can claim in full
        vm.warp(endTime + CLIFF_DURATION + (10 * VESTING_INTERVAL));

        for (uint256 i = 0; i < 5; i++) {
            vm.prank(buyers[i]);
            freshICO.claimTokens();
        }

        assertEq(freshToken.balanceOf(address(freshICO)), 0);

        vm.prank(freshICO.owner());
        vm.expectRevert(OgICO.OgICO__NoTokensToClaim.selector);
        freshICO.withdrawUnsoldTokens();
    }

    /*//////////////////////////////////////////////////////////////
                    4. WITHDRAW FUNDS
    //////////////////////////////////////////////////////////////*/

    function testWithdrawFundsSuccess() public {
        vm.warp(startTime);
        _meetSoftCap(500);
        warpToAfterICO();

        uint256 preOwnerBalance = owner.balance;
        uint256 contractEthBefore = address(ogICO).balance;

        vm.expectEmit(true, true, true, true);
        emit OgICO.FundsWithdrawn(owner, contractEthBefore);

        vm.prank(owner);
        ogICO.withdrawFunds();

        assertEq(owner.balance, preOwnerBalance + contractEthBefore);
        assertEq(address(ogICO).balance, 0);
    }

    function testWithdrawFundsRevertsIfStillActive() public {
        vm.warp(startTime);
        _meetSoftCap(600);

        vm.prank(owner);
        vm.expectRevert(OgICO.OgICO__ICOIsActive.selector);
        ogICO.withdrawFunds();
    }

    function testWithdrawFundsRevertsIfSoftCapNotMet() public {
        warpToAfterICO();

        vm.prank(owner);
        vm.expectRevert(OgICO.OgICO__SoftCapNotReached.selector);
        ogICO.withdrawFunds();
    }

    function testWithdrawFundsRevertsIfNotOwner() public {
        vm.warp(startTime);
        _meetSoftCap(700);
        warpToAfterICO();

        vm.prank(user1);
        vm.expectRevert();
        ogICO.withdrawFunds();
    }

    // owner here has no receive/fallback, so the ETH payout should fail and revert
    function testWithdrawFundsRevertsOnTransferFailure() public {
        RevertingOwner revertingOwner =
            new RevertingOwner(address(ogToken), address(priceFeed), startTime, endTime, hardCap, softCap);
        OgICO revertingIco = revertingOwner.ico();

        ogToken.transfer(address(revertingIco), 60_000 * 1e18);

        vm.warp(startTime);
        uint256 ethRequired = revertingIco.getEthCostForTokens(MAX_PURCHASE);
        for (uint256 i = 1; i <= 6; i++) {
            address buyer = address(uint160(i + 800));
            vm.deal(buyer, ethRequired);
            vm.prank(buyer);
            revertingIco.buyTokens{value: ethRequired}();
        }

        vm.warp(endTime + 1 days);

        vm.expectRevert(OgICO.OgICO__TransferFailed.selector);
        revertingOwner.callWithdrawFunds();
    }

    /*//////////////////////////////////////////////////////////////
                    5. RESCUE ANY ERC20
    //////////////////////////////////////////////////////////////*/

    function testRescueAnyERC20Success() public {
        OgToken dummyToken = new OgToken(1000 * 1e18);
        dummyToken.transfer(address(ogICO), 500 * 1e18);

        uint256 preBalance = dummyToken.balanceOf(owner);

        vm.expectEmit(true, true, true, true);
        emit OgICO.TokensRescued(address(dummyToken), owner, 500 * 1e18);

        vm.prank(owner);
        ogICO.rescueAnyERC20(address(dummyToken), owner, 500 * 1e18);

        assertEq(dummyToken.balanceOf(owner) - preBalance, 500 * 1e18);
    }

    // main sale token should never be rescuable this way
    function testRescueAnyERC20RevertsIfMainToken() public {
        vm.prank(owner);
        vm.expectRevert(OgICO.OgICO__CannotRescueMainToken.selector);
        ogICO.rescueAnyERC20(address(ogToken), owner, 1 * 1e18);
    }

    function testRescueAnyERC20RevertsIfNotOwner() public {
        OgToken dummyToken = new OgToken(1000 * 1e18);
        dummyToken.transfer(address(ogICO), 500 * 1e18);

        vm.prank(user1);
        vm.expectRevert();
        ogICO.rescueAnyERC20(address(dummyToken), user1, 500 * 1e18);
    }

    /*//////////////////////////////////////////////////////////////
                        6. BUY TOKENS
    //////////////////////////////////////////////////////////////*/

    function testBuyTokensBeforeStartReverts() public {
        vm.warp(startTime - 1);
        vm.deal(user1, 1 ether);
        vm.prank(user1);
        vm.expectRevert(OgICO.OgICO__ICOIsNotActive.selector);
        ogICO.buyTokens{value: 0.01 ether}();
    }

    function testBuyTokensAfterEndReverts() public {
        vm.warp(endTime + 100);
        vm.deal(user1, 1 ether);
        vm.prank(user1);
        vm.expectRevert(OgICO.OgICO__ICOIsNotActive.selector);
        ogICO.buyTokens{value: 0.01 ether}();
    }

    function testBuyTokensRevertsIfPaused() public {
        vm.prank(owner);
        ogICO.pause();

        vm.warp(startTime + 100);
        vm.deal(user1, 1 ether);
        vm.prank(user1);
        vm.expectRevert();
        ogICO.buyTokens{value: 0.01 ether}();
    }

    function testBuyTokensSuccess() public {
        vm.warp(startTime + 100);
        uint256 tokenAmountToBuy = 100 * 1e18;
        uint256 ethRequired = ogICO.getEthCostForTokens(tokenAmountToBuy);

        vm.deal(user1, ethRequired);

        vm.expectEmit(true, true, true, true);
        emit OgICO.TokensPurchased(user1, ethRequired, tokenAmountToBuy);

        vm.prank(user1);
        ogICO.buyTokens{value: ethRequired}();

        assertEq(ogICO.getUserAllocation(user1), tokenAmountToBuy);
        assertEq(ogICO.getUserEthContribution(user1), ethRequired);
        assertEq(ogICO.getTotalTokensSold(), tokenAmountToBuy);
    }

    function testFuzz_BuyTokensWithinLimits(uint256 tokenAmount) public {
        tokenAmount = bound(tokenAmount, MIN_PURCHASE, MAX_PURCHASE);

        vm.warp(startTime + 1);
        uint256 ethRequired = ogICO.getEthCostForTokens(tokenAmount);

        // eth to token to eth round trip loses a bit to rounding, check against
        // what the contract actually credits
        uint256 expectedTokenAmount = ogICO.getTokenAmount(ethRequired);

        vm.deal(user1, ethRequired);
        vm.prank(user1);
        ogICO.buyTokens{value: ethRequired}();

        assertEq(ogICO.getUserAllocation(user1), expectedTokenAmount);
        assertEq(ogICO.getUserEthContribution(user1), ethRequired);
    }

    function testBuyTokensRevertsBelowMinLimit() public {
        vm.warp(startTime + 100);
        uint256 ethRequired = ogICO.getEthCostForTokens(5 * 1e18);

        vm.deal(user1, ethRequired);
        vm.prank(user1);
        vm.expectRevert(OgICO.OgICO__PurchaseAmountMustBeWithinLimits.selector);
        ogICO.buyTokens{value: ethRequired}();
    }

    function testBuyTokensRevertsAboveMaxLimit() public {
        vm.warp(startTime + 100);
        uint256 ethRequired = ogICO.getEthCostForTokens(15_000 * 1e18);

        vm.deal(user1, ethRequired);
        vm.prank(user1);
        vm.expectRevert(OgICO.OgICO__PurchaseAmountMustBeWithinLimits.selector);
        ogICO.buyTokens{value: ethRequired}();
    }

    function testBuyTokensSucceedsAtExactHardCap() public {
        vm.warp(startTime);
        _fillHardCap(1000); // 6 buyers x MAX_PURCHASE = 60,000, exactly the hard cap

        assertEq(ogICO.getTotalTokensSold(), hardCap);
    }

    function testBuyTokensRevertsIfHardCapExceeded() public {
        vm.warp(startTime);
        _fillHardCap(2000);

        // 7th buyer, even the minimum pushes past the hard cap
        address buyer = address(uint160(2100));
        uint256 ethRequired = ogICO.getEthCostForTokens(MIN_PURCHASE);
        vm.deal(buyer, ethRequired);
        vm.prank(buyer);
        vm.expectRevert(OgICO.OgICO__HardCapExceeded.selector);
        ogICO.buyTokens{value: ethRequired}();
    }

    function testBuyTokensRevertsIfInsufficientContractBalance() public {
        OgToken freshToken = new OgToken(INITIAL_SUPPLY);
        MockV3Aggregator freshFeed = new MockV3Aggregator(8, 2000e8);
        OgICO freshICO = new OgICO(address(freshToken), address(freshFeed), startTime, endTime, hardCap, softCap);

        // only 5,000 deposited, short of the 60,000 hard cap
        freshToken.transfer(address(freshICO), 5_000 * 1e18);

        vm.warp(startTime);
        uint256 ethRequired = freshICO.getEthCostForTokens(MAX_PURCHASE);
        address buyer = address(uint160(9000));
        vm.deal(buyer, ethRequired);
        vm.prank(buyer);
        vm.expectRevert(OgICO.OgICO__InsufficientTokensAvailable.selector);
        freshICO.buyTokens{value: ethRequired}();
    }

    /*//////////////////////////////////////////////////////////////
        7. CLAIM TOKENS & VESTING
    //////////////////////////////////////////////////////////////*/

    function testClaimTokensRevertsIfIcoStillActive() public {
        vm.warp(startTime + 100);
        _meetSoftCap(3000);

        vm.prank(user1);
        vm.expectRevert(OgICO.OgICO__ICOIsActive.selector);
        ogICO.claimTokens();
    }

    function testClaimTokensRevertsIfSoftCapNotMet() public {
        warpToAfterICO();

        vm.prank(user1);
        vm.expectRevert(OgICO.OgICO__SoftCapNotReached.selector);
        ogICO.claimTokens();
    }

    function testClaimTokensRevertsIfNoAllocation() public {
        vm.warp(startTime + 100);
        _meetSoftCap(3100);
        warpToAfterICO();

        vm.prank(user1); // never bought anything
        vm.expectRevert(OgICO.OgICO__NoTokensToClaim.selector);
        ogICO.claimTokens();
    }

    function testClaimTokensRevertsBeforeCliff() public {
        vm.warp(startTime + 100);
        _meetSoftCap(3200);

        uint256 userEthReq = ogICO.getEthCostForTokens(100 * 1e18);
        vm.deal(user1, userEthReq);
        vm.prank(user1);
        ogICO.buyTokens{value: userEthReq}();

        vm.warp(endTime + 1); // ended but cliff not reached

        vm.prank(user1);
        vm.expectRevert(OgICO.OgICO__NothingAvailableToClaimYet.selector);
        ogICO.claimTokens();
    }

    // checks all 4 vesting steps unlock 25% each, in order
    function testClaimTokensStepwiseVesting() public {
        vm.warp(startTime + 100);
        _meetSoftCap(3300);

        uint256 userEthReq = ogICO.getEthCostForTokens(100 * 1e18);
        vm.deal(user1, userEthReq);
        vm.prank(user1);
        ogICO.buyTokens{value: userEthReq}();

        // at the cliff, 25% unlocked
        vm.warp(endTime + CLIFF_DURATION);
        vm.expectEmit(true, true, true, true);
        emit OgICO.TokensClaimed(user1, 25 * 1e18);
        vm.prank(user1);
        ogICO.claimTokens();
        assertEq(ogToken.balanceOf(user1), 25 * 1e18);

        // nothing new right away
        vm.prank(user1);
        vm.expectRevert(OgICO.OgICO__NothingAvailableToClaimYet.selector);
        ogICO.claimTokens();

        // one interval later, 50% total
        vm.warp(endTime + CLIFF_DURATION + VESTING_INTERVAL);
        vm.prank(user1);
        ogICO.claimTokens();
        assertEq(ogToken.balanceOf(user1), 50 * 1e18);

        // far past all intervals, rest unlocks at once
        vm.warp(endTime + CLIFF_DURATION + (10 * VESTING_INTERVAL));
        vm.prank(user1);
        ogICO.claimTokens();
        assertEq(ogToken.balanceOf(user1), 100 * 1e18);

        // fully claimed now
        vm.prank(user1);
        vm.expectRevert(OgICO.OgICO__NothingAvailableToClaimYet.selector);
        ogICO.claimTokens();
    }

    function testClaimTokensRevertsIfPaused() public {
        vm.warp(startTime + 100);
        _meetSoftCap(3400);

        uint256 userEthReq = ogICO.getEthCostForTokens(100 * 1e18);
        vm.deal(user1, userEthReq);
        vm.prank(user1);
        ogICO.buyTokens{value: userEthReq}();

        vm.warp(endTime + CLIFF_DURATION);

        vm.prank(owner);
        ogICO.pause();

        vm.prank(user1);
        vm.expectRevert();
        ogICO.claimTokens();
    }

    /*//////////////////////////////////////////////////////////////
                        8. CLAIM REFUND
    //////////////////////////////////////////////////////////////*/

    function testClaimRefundSuccess() public {
        vm.warp(startTime + 100);
        uint256 ethRequired = ogICO.getEthCostForTokens(100 * 1e18);

        vm.deal(user1, ethRequired);
        vm.prank(user1);
        ogICO.buyTokens{value: ethRequired}();

        warpToAfterICO(); // small buyer only, soft cap not met

        uint256 preEth = user1.balance;

        vm.expectEmit(true, true, true, true);
        emit OgICO.RefundClaimed(user1, ethRequired);

        vm.prank(user1);
        ogICO.claimRefund();

        assertEq(user1.balance - preEth, ethRequired);
        assertEq(ogICO.getUserAllocation(user1), 0);
        assertEq(ogICO.getUserEthContribution(user1), 0);
    }

    function testClaimRefundRevertsIfIcoStillActive() public {
        vm.warp(startTime + 100);
        vm.deal(user1, 1 ether);
        vm.prank(user1);
        ogICO.buyTokens{value: 0.05 ether}();

        vm.prank(user1);
        vm.expectRevert(OgICO.OgICO__ICOIsActive.selector);
        ogICO.claimRefund();
    }

    function testClaimRefundRevertsIfSoftCapMet() public {
        vm.warp(startTime);
        _meetSoftCap(4000);
        warpToAfterICO();

        address buyer = address(uint160(4001));
        vm.prank(buyer);
        vm.expectRevert(OgICO.OgICO__RefundNotAvailable.selector);
        ogICO.claimRefund();
    }

    function testClaimRefundRevertsIfNoContribution() public {
        warpToAfterICO(); // soft cap not met, nobody bought anything either

        vm.prank(user1);
        vm.expectRevert(OgICO.OgICO__NoContributionToRefund.selector);
        ogICO.claimRefund();
    }

    function testClaimRefundRevertsOnTransferFailure() public {
        // no receive/fallback here, so refund payout should fail
        RevertingReceiver receiver = new RevertingReceiver(ogICO);

        vm.warp(startTime + 100);
        uint256 ethRequired = ogICO.getEthCostForTokens(100 * 1e18);

        vm.deal(address(this), ethRequired);
        receiver.buy{value: ethRequired}();

        warpToAfterICO();

        vm.expectRevert(OgICO.OgICO__TransferFailed.selector);
        receiver.refund();
    }

    function testClaimRefundDecreasesTotalTokensSold() public {
        vm.warp(startTime + 100);
        uint256 ethRequired = ogICO.getEthCostForTokens(100 * 1e18);

        vm.deal(user1, ethRequired);
        vm.prank(user1);
        ogICO.buyTokens{value: ethRequired}();
        assertEq(ogICO.getTotalTokensSold(), 100 * 1e18);

        warpToAfterICO();

        vm.prank(user1);
        ogICO.claimRefund();

        assertEq(ogICO.getTotalTokensSold(), 0);
    }

    /*//////////////////////////////////////////////////////////////
        9. ORACLE & MATH GETTERS
    //////////////////////////////////////////////////////////////*/

    function testGetTokenAmountAndEthCost() public view {
        uint256 tokensOut = ogICO.getTokenAmount(1 ether);
        assertGt(tokensOut, 0);

        uint256 ethBack = ogICO.getEthCostForTokens(tokensOut);
        assertApproxEqRel(ethBack, 1 ether, 1e15);
    }

    /*//////////////////////////////////////////////////////////////
        10. USER STATE GETTERS
    //////////////////////////////////////////////////////////////*/

    function testUserGetters() public {
        vm.warp(startTime + 100);
        uint256 tokenAmountToBuy = 200 * 1e18;
        uint256 ethRequired = ogICO.getEthCostForTokens(tokenAmountToBuy);

        vm.deal(user1, ethRequired);
        vm.prank(user1);
        ogICO.buyTokens{value: ethRequired}();

        assertEq(ogICO.getUserAllocation(user1), tokenAmountToBuy);
        assertEq(ogICO.getUserEthContribution(user1), ethRequired);
    }

    function testGetClaimableTokensRevertsIfIcoStillActiveOrSoftCapNotMet() public {
        vm.warp(startTime + 100); // still active
        vm.expectRevert(OgICO.OgICO__NothingAvailableToClaimYet.selector);
        ogICO.getClaimableTokens(user1);

        warpToAfterICO(); // ended but soft cap not met
        vm.expectRevert(OgICO.OgICO__NothingAvailableToClaimYet.selector);
        ogICO.getClaimableTokens(user1);
    }

    function testGetClaimableTokensRevertsIfNoAllocation() public {
        vm.warp(startTime);
        _meetSoftCap(5000);
        warpToAfterICO();

        vm.expectRevert(OgICO.OgICO__NoTokensToClaim.selector);
        ogICO.getClaimableTokens(user1);
    }

    function testGetClaimableTokensRevertsBeforeCliff() public {
        vm.warp(startTime + 100);
        _meetSoftCap(5100);

        uint256 userEthReq = ogICO.getEthCostForTokens(100 * 1e18);
        vm.deal(user1, userEthReq);
        vm.prank(user1);
        ogICO.buyTokens{value: userEthReq}();

        vm.warp(endTime + 1);

        vm.expectRevert(OgICO.OgICO__NothingAvailableToClaimYet.selector);
        ogICO.getClaimableTokens(user1);
    }

    function testGetClaimableTokensReturnsCorrectAmount() public {
        vm.warp(startTime + 100);
        _meetSoftCap(5200);

        uint256 userEthReq = ogICO.getEthCostForTokens(100 * 1e18);
        vm.deal(user1, userEthReq);
        vm.prank(user1);
        ogICO.buyTokens{value: userEthReq}();

        vm.warp(endTime + CLIFF_DURATION);
        assertEq(ogICO.getClaimableTokens(user1), 25 * 1e18);
    }

    function testGetClaimableTokensRevertsAfterFullyClaimed() public {
        vm.warp(startTime + 100);
        _meetSoftCap(5300);

        uint256 userEthReq = ogICO.getEthCostForTokens(100 * 1e18);
        vm.deal(user1, userEthReq);
        vm.prank(user1);
        ogICO.buyTokens{value: userEthReq}();

        vm.warp(endTime + CLIFF_DURATION + (10 * VESTING_INTERVAL));
        vm.prank(user1);
        ogICO.claimTokens();

        vm.expectRevert(OgICO.OgICO__NothingAvailableToClaimYet.selector);
        ogICO.getClaimableTokens(user1);
    }

    /*//////////////////////////////////////////////////////////////
        11. PROTOCOL METADATA GETTERS
    //////////////////////////////////////////////////////////////*/

    function testProtocolMetadataGetters() public view {
        assertEq(ogICO.getOgTokenAddress(), address(ogToken));

        (uint256 minPurchase, uint256 maxPurchase,,,,) = ogICO.getICOConstants();
        assertGt(minPurchase, 0);
        assertGt(maxPurchase, 0);
    }

    function testGetTotalTokensSold() public {
        assertEq(ogICO.getTotalTokensSold(), 0);

        vm.warp(startTime + 100);
        uint256 tokenAmountToBuy = 100 * 1e18;
        uint256 ethRequired = ogICO.getEthCostForTokens(tokenAmountToBuy);

        vm.deal(user1, ethRequired);
        vm.prank(user1);
        ogICO.buyTokens{value: ethRequired}();

        assertEq(ogICO.getTotalTokensSold(), tokenAmountToBuy);
    }
}

/*//////////////////////////////////////////////////////////////
                        TEST HELPER CONTRACTS
//////////////////////////////////////////////////////////////*/

// no receive/fallback on purpose, forces claimRefund's transfer to fail
contract RevertingReceiver {
    OgICO public ico;

    constructor(OgICO _ico) {
        ico = _ico;
    }

    function buy() external payable {
        ico.buyTokens{value: msg.value}();
    }

    function refund() external {
        ico.claimRefund();
    }
}

// no receive/fallback on purpose, forces withdrawFunds's transfer to fail
contract RevertingOwner {
    OgICO public ico;

    constructor(
        address ogtAddress,
        address priceFeedAddress,
        uint256 startTime,
        uint256 endTime,
        uint256 hardCap,
        uint256 softCap
    ) {
        ico = new OgICO(ogtAddress, priceFeedAddress, startTime, endTime, hardCap, softCap);
    }

    function callWithdrawFunds() external {
        ico.withdrawFunds();
    }
}
