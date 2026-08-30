// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {OgToken} from "./OgToken.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {OracleLib} from "./libraries/OracleLib.sol";

/**
 * @title OgICO
 * @author Mohd Shariq
 * @notice Professional Token Sale (ICO) contract supporting live Chainlink price feeds,
 *         USD-denominated purchase limits, and multi-step linear vesting.
 */

contract OgICO is ReentrancyGuard, Ownable, Pausable {
    using SafeERC20 for OgToken;
    using SafeERC20 for IERC20;

    /*//////////////////////////////////////////////////////////////
                                ERRORS
    //////////////////////////////////////////////////////////////*/
    error OgICO__StartTimeMustBeBeforeEndTime();
    error OgICO__HardCapMustBeGreaterThanZero();
    error OgICO__HardCapExceedsMaximumLimit();
    error OgICO__SoftCapMustBeAtLeast50PercentOfHardCap();
    error OgICO__ICOIsNotActive();
    error OgICO__PurchaseAmountMustBeWithinLimits();
    error OgICO__HardCapExceeded();
    error OgICO__ICOIsActive();
    error OgICO__NoContributionToRefund();
    error OgICO__RefundNotAvailable();
    error OgICO__TransferFailed();
    error OgICO__SoftCapNotReached();
    error OgICO__NoTokensToClaim();
    error OgICO__NothingAvailableToClaimYet();
    error OgICO__CannotRescueMainToken();
    error OgICO__AmountMustBeGreaterThanZero();
    error OgICO__ICOStillActiveOrFailed();
    error OgICO__InsufficientTokensAvailable();

    /*//////////////////////////////////////////////////////////////
                                EVENTS
    //////////////////////////////////////////////////////////////*/
    event TokensPurchased(address indexed buyer, uint256 ethAmount, uint256 tokenAmount);
    event TokensClaimed(address indexed claimer, uint256 amount);
    event RefundClaimed(address indexed refunder, uint256 amount);
    event FundsWithdrawn(address indexed owner, uint256 amount);
    event ICOPaused(address indexed account);
    event ICOUnpaused(address indexed account);
    event TokensRescued(address indexed token, address indexed to, uint256 amount);
    event TokensDeposited(address indexed owner, uint256 amount);
    event UnsoldTokensWithdrawn(address indexed owner, uint256 amount);

    /*//////////////////////////////////////////////////////////////
                            STATE VARIABLES
    //////////////////////////////////////////////////////////////*/
    OgToken private immutable i_ogt;
    AggregatorV3Interface private immutable i_priceFeed;
    uint256 public immutable i_startTime;
    uint256 public immutable i_endTime;
    uint256 public immutable i_hardCap; // Hard cap in OGT tokens
    uint256 public immutable i_softCap; // Soft cap in OGT tokens

    uint256 private constant PRECISION = 1e18;
    uint256 private constant MAX_ALLOWED_HARD_CAP = 100000 * 1e18; // Maximum limit 100,000 tokens
    uint256 private constant LEGACY_PRICE = 1 ether; // Kept for legacy reference
    uint256 private constant MAX_PURCHASE = 10000 * 1e18; // Max token allocation per address ($10,000)
    uint256 private constant MIN_PURCHASE = 10 * 1e18; // Min token allocation per address ($10)

    // Vesting Constants
    uint256 private constant CLIFF_DURATION = 90 days; // 3 months initial lock after ICO end
    uint256 private constant VESTING_INTERVAL = 90 days; // 3 months interval per step
    uint256 private constant TOTAL_STEPS = 4; // 4 steps of 25% each

    uint256 public s_totalRaisedFunds; // Tracks total ETH raised (used for refunds/fund withdrawal)
    uint256 public s_totalTokensSold; // Tracks total OGT tokens sold, used for hard/soft cap comparisons
    uint256 public s_totalTokensClaimed; // sum of tokens claimed by everyone

    /*//////////////////////////////////////////////////////////////
                                MAPPINGS
    //////////////////////////////////////////////////////////////*/
    mapping(address => uint256) public s_ethContributions; // Tracks user's ETH contribution for refunds
    mapping(address => uint256) public s_tokensClaimed; // Tracks tokens already claimed by user
    mapping(address => uint256) public s_tokenAllocations; // Tracks total OGT tokens allocated per user

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/
    constructor(
        address ogtAddress,
        address priceFeedAddress,
        uint256 startTime,
        uint256 endTime,
        uint256 hardCap,
        uint256 softCap
    ) Ownable(msg.sender) {
        if (startTime >= endTime) {
            revert OgICO__StartTimeMustBeBeforeEndTime();
        }
        if (hardCap == 0) {
            revert OgICO__HardCapMustBeGreaterThanZero();
        }
        if (hardCap > MAX_ALLOWED_HARD_CAP) {
            revert OgICO__HardCapExceedsMaximumLimit();
        }
        if (softCap < (hardCap * 50) / 100) {
            revert OgICO__SoftCapMustBeAtLeast50PercentOfHardCap();
        }

        i_ogt = OgToken(ogtAddress);
        i_priceFeed = AggregatorV3Interface(priceFeedAddress);
        i_startTime = startTime;
        i_endTime = endTime;
        i_hardCap = hardCap;
        i_softCap = softCap;
    }

    /*//////////////////////////////////////////////////////////////
                            ADMIN FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Allows the owner to pause the ICO
    function pause() external onlyOwner {
        _pause();
        emit ICOPaused(msg.sender);
    }

    /// @notice Allows the owner to unpause the ICO
    function unpause() external onlyOwner {
        _unpause();
        emit ICOUnpaused(msg.sender);
    }

    /**
     * @notice Allows the owner to deposit OGT tokens into the ICO contract for user claims.
     * @param amount The amount of tokens to deposit.
     */
    function depositTokens(uint256 amount) external onlyOwner {
        if (amount == 0) {
            revert OgICO__AmountMustBeGreaterThanZero();
        }
        i_ogt.safeTransferFrom(msg.sender, address(this), amount);
        emit TokensDeposited(msg.sender, amount);
    }

    /**
     * @notice Allows the owner to withdraw leftover/unsold tokens after a successful ICO has concluded.
     */
    function withdrawUnsoldTokens() external onlyOwner nonReentrant {
        if (block.timestamp <= i_endTime || s_totalTokensSold < i_softCap) {
            revert OgICO__ICOStillActiveOrFailed();
        }

        // Reserve the tokens that buyers have purchased but not yet claimed
        uint256 reservedForClaims = s_totalTokensSold - s_totalTokensClaimed;
        uint256 contractBalance = i_ogt.balanceOf(address(this));

        if (contractBalance <= reservedForClaims) {
            revert OgICO__NoTokensToClaim();
        }

        uint256 withdrawable = contractBalance - reservedForClaims;

        i_ogt.safeTransfer(owner(), withdrawable);
        emit UnsoldTokensWithdrawn(owner(), withdrawable);
    }

    /**
     * @notice Allows the contract owner to withdraw raised ETH funds after a successful ICO (soft cap reached).
     */
    function withdrawFunds() external onlyOwner nonReentrant {
        // Ensure the ICO has finished
        if (block.timestamp <= i_endTime) {
            revert OgICO__ICOIsActive();
        }

        // Ensure the soft cap was reached (token-based) before allowing fund withdrawal
        if (s_totalTokensSold < i_softCap) {
            revert OgICO__SoftCapNotReached();
        }

        uint256 amountToWithdraw = address(this).balance;

        // Transfer total contract balance to the owner securely
        (bool success,) = payable(owner()).call{value: amountToWithdraw}("");
        if (!success) {
            revert OgICO__TransferFailed();
        }

        emit FundsWithdrawn(owner(), amountToWithdraw);
    }

    /**
     * @notice Allows the owner to recover any mistakenly sent ERC20 tokens, excluding the main sale token.
     */
    function rescueAnyERC20(address tokenAddress, address to, uint256 amount) external onlyOwner nonReentrant {
        // Prevent accidental or malicious rescue of the main project token
        if (tokenAddress == address(i_ogt)) {
            revert OgICO__CannotRescueMainToken();
        }

        IERC20(tokenAddress).safeTransfer(to, amount);
        emit TokensRescued(tokenAddress, to, amount);
    }

    /*//////////////////////////////////////////////////////////////
                               FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Allows users to buy OGT tokens using ETH during the active ICO period.
     */
    function buyTokens() external payable nonReentrant whenNotPaused {
        // Check if the ICO is currently active based on start and end time
        if (block.timestamp < i_startTime || block.timestamp > i_endTime) {
            revert OgICO__ICOIsNotActive();
        }

        // Calculate the corresponding token amount for the sent ETH using Chainlink price feed
        uint256 tokenAmount = getTokenAmount(msg.value);

        // Ensure user's total purchased token allocation stays within min and max purchase limits
        uint256 senderAllocation = s_tokenAllocations[msg.sender];
        if (senderAllocation + tokenAmount < MIN_PURCHASE || senderAllocation + tokenAmount > MAX_PURCHASE) {
            revert OgICO__PurchaseAmountMustBeWithinLimits();
        }

        // Ensure total tokens sold do not exceed the predefined hard cap (token-based cap)
        if (s_totalTokensSold + tokenAmount > i_hardCap) {
            revert OgICO__HardCapExceeded();
        }

        // NEW: Ensure the contract actually holds enough OGT to cover this sale,
        // preventing a scenario where later buyers/claimers can't be paid out
        if (i_ogt.balanceOf(address(this)) < s_totalTokensSold + tokenAmount) {
            revert OgICO__InsufficientTokensAvailable();
        }

        // Update state variables for contributions, raised funds, token sales, and allocations
        s_ethContributions[msg.sender] += msg.value;
        s_totalRaisedFunds += msg.value;
        s_totalTokensSold += tokenAmount;
        s_tokenAllocations[msg.sender] += tokenAmount;

        // Emit purchase event
        emit TokensPurchased(msg.sender, msg.value, tokenAmount);
    }

    /**
     * @notice Allows users to claim their vested tokens stepwise after the ICO successfully concludes and cliff period passes.
     */
    function claimTokens() external nonReentrant whenNotPaused {
        // Ensure the ICO period has officially ended
        if (block.timestamp <= i_endTime) {
            revert OgICO__ICOIsActive();
        }

        // Ensure the soft cap was successfully reached (token-based); otherwise, tokens cannot be claimed
        if (s_totalTokensSold < i_softCap) {
            revert OgICO__SoftCapNotReached();
        }

        // Check if the user has any token allocation to claim
        uint256 totalAllocation = s_tokenAllocations[msg.sender];
        if (totalAllocation == 0) {
            revert OgICO__NoTokensToClaim();
        }

        // Calculate total vested amount based on the current timestamp
        uint256 vestedAmount = _calculateVestedAmount(totalAllocation, block.timestamp);
        uint256 alreadyClaimed = s_tokensClaimed[msg.sender];

        // Ensure there are newly unlocked tokens available to claim
        if (vestedAmount <= alreadyClaimed) {
            revert OgICO__NothingAvailableToClaimYet();
        }

        uint256 amountToClaim = vestedAmount - alreadyClaimed;
        s_tokensClaimed[msg.sender] = alreadyClaimed + amountToClaim;
        s_totalTokensClaimed += amountToClaim;
        // Safely transfer the claimable token amount to the user
        i_ogt.safeTransfer(msg.sender, amountToClaim);
        emit TokensClaimed(msg.sender, amountToClaim);
    }

    /**
     * @dev Internal helper function to calculate the vested token amount over time based on cliff and steps.
     * @param totalAllocation Total tokens allocated to the user.
     * @param currentTime Current block timestamp.
     */
    function _calculateVestedAmount(uint256 totalAllocation, uint256 currentTime) internal view returns (uint256) {
        // Return error if current time hasn't crossed the cliff duration after ICO end
        if (currentTime < i_endTime + CLIFF_DURATION) {
            revert OgICO__NothingAvailableToClaimYet();
        }
        uint256 timeSinceCliff = currentTime - (i_endTime + CLIFF_DURATION);
        uint256 stepsPassed = 1 + (timeSinceCliff / VESTING_INTERVAL);

        // Cap the maximum steps to total steps (100% allocation)
        if (stepsPassed > TOTAL_STEPS) {
            stepsPassed = TOTAL_STEPS;
        }

        return (totalAllocation * stepsPassed) / TOTAL_STEPS;
    }

    /**
     * @notice Allows contributors to claim a full refund of their ETH if the ICO fails to reach the soft cap.
     */
    function claimRefund() external nonReentrant {
        // Ensure the ICO period has concluded before allowing refunds
        if (block.timestamp <= i_endTime) {
            revert OgICO__ICOIsActive();
        }

        // Refunds are only available if the soft cap was NOT reached (token-based)
        if (s_totalTokensSold >= i_softCap) {
            revert OgICO__RefundNotAvailable();
        }

        // Verify that the user actually made a contribution
        uint256 ethAmount = s_ethContributions[msg.sender];
        if (ethAmount == 0) {
            revert OgICO__NoContributionToRefund();
        }

        // NEW: Keep totalTokensSold accurate by removing this user's allocation from it
        uint256 refundedTokenAmount = s_tokenAllocations[msg.sender];
        s_totalTokensSold -= refundedTokenAmount;

        // Reset user contribution and allocation states before making external calls (Checks-Effects-Interactions)
        s_ethContributions[msg.sender] = 0;
        s_tokenAllocations[msg.sender] = 0;

        // Transfer the contributed ETH back to the user securely
        (bool success,) = payable(msg.sender).call{value: ethAmount}("");
        if (!success) {
            revert OgICO__TransferFailed();
        }

        emit RefundClaimed(msg.sender, ethAmount);
    }

    /*//////////////////////////////////////////////////////////////
                            GETTER FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Calculates token amount equivalent to sent ETH using Chainlink price feed oracle.
     */
    function getTokenAmount(uint256 ethAmount) public view returns (uint256) {
        (, int256 price,,,) = OracleLib.staleCheckLatestRoundData(i_priceFeed);
        uint256 ethPriceInUsd = uint256(price);
        uint256 usdValue = (ethAmount * ethPriceInUsd) / 1e8;

        // Simplified: (usdValue * PRECISION) / 1e18 was a no-op since PRECISION == 1e18
        return usdValue;
    }

    /**
     * @notice Helper function for frontend UI to calculate the exact ETH cost required for a desired token amount.
     * @param tokenAmount The desired amount of OGT tokens.
     * @return The required ETH amount in wei.
     */
    function getEthCostForTokens(uint256 tokenAmount) external view returns (uint256) {
        (, int256 price,,,) = OracleLib.staleCheckLatestRoundData(i_priceFeed);
        uint256 ethPriceInUsd = uint256(price); // 8 decimals from Chainlink

        // Formula to calculate precise ETH wei needed for given token amount
        uint256 ethCost = (tokenAmount * 1e8) / ethPriceInUsd;
        return ethCost;
    }

    function getUserAllocation(address user) external view returns (uint256) {
        return s_tokenAllocations[user];
    }

    function getUserEthContribution(address user) external view returns (uint256) {
        return s_ethContributions[user];
    }

    /**
     * @notice Returns the total number of OGT tokens sold so far, used for hard/soft cap tracking.
     */
    function getTotalTokensSold() external view returns (uint256) {
        return s_totalTokensSold;
    }

    function getClaimableTokens(address user) external view returns (uint256) {
        // Soft cap check now uses tokens sold, not ETH raised
        if (block.timestamp <= i_endTime || s_totalTokensSold < i_softCap) {
            revert OgICO__NothingAvailableToClaimYet();
        }

        uint256 totalAllocation = s_tokenAllocations[user];
        if (totalAllocation == 0) {
            revert OgICO__NoTokensToClaim();
        }

        uint256 vestedAmount = _calculateVestedAmount(totalAllocation, block.timestamp);
        uint256 alreadyClaimed = s_tokensClaimed[user];

        if (vestedAmount <= alreadyClaimed) {
            revert OgICO__NothingAvailableToClaimYet();
        }

        return vestedAmount - alreadyClaimed;
    }

    function getOgTokenAddress() external view returns (address) {
        return address(i_ogt);
    }

    function getICOConstants()
        external
        pure
        returns (
            uint256 minPurchase,
            uint256 maxPurchase,
            uint256 tokenPrice,
            uint256 cliffDuration,
            uint256 vestingInterval,
            uint256 totalSteps
        )
    {
        return (MIN_PURCHASE, MAX_PURCHASE, LEGACY_PRICE, CLIFF_DURATION, VESTING_INTERVAL, TOTAL_STEPS);
    }
}
