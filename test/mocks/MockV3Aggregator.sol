// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

contract MockV3Aggregator is AggregatorV3Interface {
    uint256 public constant version = 0;

    uint8 public decimals;
    int256 public latestAnswer;
    uint256 public latestTimestamp;
    uint256 public latestRound;

    mapping(uint256 => int256) public getAnswer;
    mapping(uint256 => uint256) public getTimestamp;
    mapping(uint256 => uint256) private getStartedAt;

    // Optional per-round override for answeredInRound, used only by tests that
    // need to simulate a stale/incomplete round (answeredInRound < roundId).
    // Defaults to "not set" for every round, so normal behavior (answeredInRound == roundId)
    // is completely unchanged unless a test explicitly calls setAnsweredInRound().
    mapping(uint256 => uint80) private customAnsweredInRound;
    mapping(uint256 => bool) private hasCustomAnsweredInRound;

    constructor(uint8 _decimals, int256 _initialAnswer) {
        decimals = _decimals;
        updateAnswer(_initialAnswer);
    }

    function updateAnswer(int256 _answer) public {
        latestAnswer = _answer;
        latestTimestamp = block.timestamp;
        latestRound++;
        getAnswer[latestRound] = _answer;
        getTimestamp[latestRound] = block.timestamp;
        getStartedAt[latestRound] = block.timestamp;
    }

    function updateRoundData(uint80 _roundId, int256 _answer, uint256 _timestamp, uint256 _startedAt) public {
        latestRound = _roundId;
        latestAnswer = _answer;
        latestTimestamp = _timestamp;
        getAnswer[latestRound] = _answer;
        getTimestamp[latestRound] = _timestamp;
        getStartedAt[latestRound] = _startedAt;
    }

    /**
     * @notice Test-only helper to force a specific round's answeredInRound value,
     *         independent of its roundId. Used to simulate a stale/incomplete
     *         Chainlink round (answeredInRound < roundId).
     * @dev Does not affect any round that never calls this - default behavior
     *      (answeredInRound == roundId) is preserved everywhere else.
     */
    function setAnsweredInRound(uint256 _roundId, uint80 _answeredInRound) public {
        customAnsweredInRound[_roundId] = _answeredInRound;
        hasCustomAnsweredInRound[_roundId] = true;
    }

    function getRoundData(uint80 _roundId)
        external
        view
        override
        returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound)
    {
        uint80 resolvedAnsweredInRound = hasCustomAnsweredInRound[_roundId] ? customAnsweredInRound[_roundId] : _roundId;

        return (_roundId, getAnswer[_roundId], getStartedAt[_roundId], getTimestamp[_roundId], resolvedAnsweredInRound);
    }

    function latestRoundData()
        external
        view
        override
        returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound)
    {
        uint80 resolvedAnsweredInRound =
            hasCustomAnsweredInRound[latestRound] ? customAnsweredInRound[latestRound] : uint80(latestRound);

        return (
            uint80(latestRound),
            getAnswer[latestRound],
            getStartedAt[latestRound],
            getTimestamp[latestRound],
            resolvedAnsweredInRound
        );
    }

    function description() external pure override returns (string memory) {
        return "v0.6/tests/MockV3Aggregator.sol";
    }
}
