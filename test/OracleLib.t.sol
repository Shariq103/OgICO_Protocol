// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {OracleLib} from "../src/libraries/OracleLib.sol";
import {MockV3Aggregator} from "./mocks/MockV3Aggregator.sol";

contract OracleLibTest is Test {
    MockV3Aggregator public feed;

    // Mirror of the library's private constant, needed for test-side math
    uint256 internal constant TIMEOUT = 3 hours;

    function setUp() public {
        feed = new MockV3Aggregator(8, 2000e8);
    }

    /*//////////////////////////////////////////////////////////////
                    STALE CHECK - REVERT BRANCHES
    //////////////////////////////////////////////////////////////*/

    function testStaleCheckRevertsIfUpdatedAtIsZero() public {
        // Passing _timestamp = 0 forces getTimestamp[latestRound] = 0,
        // which latestRoundData() returns directly as updatedAt
        feed.updateRoundData({_roundId: 1, _answer: 2000e8, _timestamp: 0, _startedAt: block.timestamp});

        vm.expectRevert(OracleLib.OracleLib__StalePrice.selector);
        OracleLib.staleCheckLatestRoundData(feed);
    }

    function testStaleCheckRevertsIfAnsweredInRoundLessThanRoundId() public {
        // Force a round where the answer lags behind the current round id
        feed.updateRoundData({_roundId: 5, _answer: 2000e8, _timestamp: block.timestamp, _startedAt: block.timestamp});
        feed.setAnsweredInRound(5, 4);

        vm.expectRevert(OracleLib.OracleLib__StalePrice.selector);
        OracleLib.staleCheckLatestRoundData(feed);
    }

    function testStaleCheckRevertsIfTimeoutExceeded() public {
        uint256 updateTime = block.timestamp;
        feed.updateRoundData({_roundId: 1, _answer: 2000e8, _timestamp: updateTime, _startedAt: updateTime});

        // Warp to just past the timeout window
        vm.warp(updateTime + TIMEOUT + 1);

        vm.expectRevert(OracleLib.OracleLib__StalePrice.selector);
        OracleLib.staleCheckLatestRoundData(feed);
    }

    function testFuzz_StaleCheckRevertsForVariousStaleDurations(uint256 secondsPastTimeout) public {
        // Bound to a reasonable range past the timeout, avoiding timestamp overflow
        secondsPastTimeout = bound(secondsPastTimeout, 1, 365 days);

        uint256 updateTime = block.timestamp;
        feed.updateRoundData({_roundId: 1, _answer: 2000e8, _timestamp: updateTime, _startedAt: updateTime});

        vm.warp(updateTime + TIMEOUT + secondsPastTimeout);

        vm.expectRevert(OracleLib.OracleLib__StalePrice.selector);
        OracleLib.staleCheckLatestRoundData(feed);
    }

    function testStaleCheckRevertsIfPriceIsZero() public {
        feed.updateRoundData({_roundId: 1, _answer: 0, _timestamp: block.timestamp, _startedAt: block.timestamp});

        vm.expectRevert(OracleLib.OracleLib__InvalidPrice.selector);
        OracleLib.staleCheckLatestRoundData(feed);
    }

    function testStaleCheckRevertsIfPriceIsNegative() public {
        feed.updateRoundData({_roundId: 1, _answer: -1, _timestamp: block.timestamp, _startedAt: block.timestamp});

        vm.expectRevert(OracleLib.OracleLib__InvalidPrice.selector);
        OracleLib.staleCheckLatestRoundData(feed);
    }

    /*//////////////////////////////////////////////////////////////
                    STALE CHECK - SUCCESS / BOUNDARY
    //////////////////////////////////////////////////////////////*/

    function testStaleCheckSucceedsAtExactTimeoutBoundary() public {
        // secondsSince == TIMEOUT exactly - the check uses strict '>', so this must NOT revert
        uint256 updateTime = block.timestamp;
        feed.updateRoundData({_roundId: 1, _answer: 2000e8, _timestamp: updateTime, _startedAt: updateTime});

        vm.warp(updateTime + TIMEOUT);

        (uint80 roundId, int256 price,, uint256 updatedAt, uint80 answeredInRound) =
            OracleLib.staleCheckLatestRoundData(feed);

        assertEq(roundId, 1);
        assertEq(price, 2000e8);
        assertEq(updatedAt, updateTime);
        assertEq(answeredInRound, 1);
    }

    function testStaleCheckSucceedsWithFreshData() public {
        // Warp to a safe, sufficiently large timestamp first, avoiding underflow
        // when computing startedAt as (updateTime - 60) below
        vm.warp(1_000_000);
        uint256 updateTime = block.timestamp;

        feed.updateRoundData({_roundId: 10, _answer: 3500e8, _timestamp: updateTime, _startedAt: updateTime - 60});

        (uint80 roundId, int256 price, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound) =
            OracleLib.staleCheckLatestRoundData(feed);

        // All returned fields should exactly match what the feed provided
        assertEq(roundId, 10);
        assertEq(price, 3500e8);
        assertEq(startedAt, updateTime - 60);
        assertEq(updatedAt, updateTime);
        assertEq(answeredInRound, 10);
    }

    function testFuzz_StaleCheckSucceedsWithinTimeoutWindow(uint256 secondsWithinTimeout) public {
        // Bound to the valid [0, TIMEOUT] window where data is still considered fresh
        secondsWithinTimeout = bound(secondsWithinTimeout, 0, TIMEOUT);

        uint256 updateTime = block.timestamp;
        feed.updateRoundData({_roundId: 1, _answer: 2000e8, _timestamp: updateTime, _startedAt: updateTime});

        vm.warp(updateTime + secondsWithinTimeout);

        // Should not revert anywhere in this range
        OracleLib.staleCheckLatestRoundData(feed);
    }

    /*//////////////////////////////////////////////////////////////
                            GET TIMEOUT TESTS
    //////////////////////////////////////////////////////////////*/

    function testGetTimeoutReturnsCorrectValue() public view {
        // The priceFeed parameter is unused by getTimeout(), so any address works
        assertEq(OracleLib.getTimeout(feed), TIMEOUT);
    }
}
