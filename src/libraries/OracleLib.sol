// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

/**
 * @title OracleLib
 * @author Mohd Shariq
 * @notice Library designed to check Chainlink Oracles for stale data and invalid rounds.
 * @dev If a price feed is stale or compromised, functions using this library will revert.
 */
library OracleLib {
    error OracleLib__StalePrice();
    error OracleLib__InvalidPrice();

    // Maximum allowed time window before a price feed is considered stale (3 hours)
    uint256 private constant TIMEOUT = 3 hours;

    /**
     * @notice Retrieves latest round data from Chainlink and validates it against staleness.
     * @param priceFeed The AggregatorV3Interface price feed contract.
     * @return roundId The round ID.
     * @return price The asset price.
     * @return startedAt Timestamp when the round started.
     * @return updatedAt Timestamp when the round was updated.
     * @return answeredInRound The round ID in which the answer was computed.
     */
    function staleCheckLatestRoundData(AggregatorV3Interface priceFeed)
        public
        view
        returns (uint80, int256, uint256, uint256, uint80)
    {
        (uint80 roundId, int256 price, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound) =
            priceFeed.latestRoundData();

        // Validate round completeness and integrity
        if (updatedAt == 0 || answeredInRound < roundId) {
            revert OracleLib__StalePrice();
        }

        // NEW: Reject zero or negative prices before they can corrupt downstream math
        if (price <= 0) {
            revert OracleLib__InvalidPrice();
        }

        // Check if the price feed has exceeded the maximum timeout limit
        uint256 secondsSince = block.timestamp - updatedAt;
        if (secondsSince > TIMEOUT) {
            revert OracleLib__StalePrice();
        }

        return (roundId, price, startedAt, updatedAt, answeredInRound);
    }

    /**
     * @notice Returns the configured timeout duration.
     * @return uint256 The timeout value in seconds.
     */
    function getTimeout(
        AggregatorV3Interface /* priceFeed */
    )
        public
        pure
        returns (uint256)
    {
        return TIMEOUT;
    }
}
