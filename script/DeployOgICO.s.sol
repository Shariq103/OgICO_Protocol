// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";
import {OgToken} from "../src/OgToken.sol";
import {OgICO} from "../src/OgICO.sol";

/**
 * @title DeployOgICO
 * @notice Deployment script for the OgToken + OgICO protocol on Sepolia testnet.
 * @dev Run with:
 *      forge script script/DeployOgICO.s.sol:DeployOgICO --rpc-url sepolia --account myDeployer --broadcast --verify -vvvv
 */
contract DeployOgICO is Script {
    // Sepolia Chainlink ETH/USD price feed (8 decimals)
    address constant SEPOLIA_ETH_USD_PRICE_FEED = 0x694AA1769357215DE4FAC081bf1f309aDC325306;

    // Total OGT supply to mint at deployment (in whole tokens, decimals applied in OgToken)
    uint256 constant INITIAL_SUPPLY = 100_000; // 1,000,000 OGT

    // How many of those tokens get deposited into the ICO contract for sale/claims
    uint256 constant TOKENS_TO_DEPOSIT = 100_000 * 1e18; // 100,000 OGT

    // ICO configuration
    uint256 constant SALE_DURATION = 7 days;
    uint256 constant HARD_CAP = 100_000 * 1e18; // 100,000 tokens
    uint256 constant SOFT_CAP = 50_000 * 1e18;  // 50,000 tokens (50% of hard cap)

    function run() external returns (OgToken ogToken, OgICO ogICO) {
        // No private key read here - the --account flag on the CLI supplies
        // the signer, and Foundry will prompt for the keystore password
        vm.startBroadcast();

        // Deploy the OGT token, minting the full initial supply to the deployer
        ogToken = new OgToken(INITIAL_SUPPLY);

        // ICO window: starts a bit in the future to leave room for setup/verification
        uint256 startTime = block.timestamp + 10 minutes;
        uint256 endTime = startTime + SALE_DURATION;

        // Deploy the ICO, pointing it at the token and the live Sepolia price feed
        ogICO = new OgICO(
            address(ogToken),
            SEPOLIA_ETH_USD_PRICE_FEED,
            startTime,
            endTime,
            HARD_CAP,
            SOFT_CAP
        );

        // Fund the ICO with tokens available for sale/claims
        ogToken.approve(address(ogICO), TOKENS_TO_DEPOSIT);
        ogICO.depositTokens(TOKENS_TO_DEPOSIT);

        vm.stopBroadcast();

        console.log("Deployer:", msg.sender);
        console.log("OgToken deployed at:", address(ogToken));
        console.log("OgICO deployed at:", address(ogICO));
        console.log("ICO starts at:", startTime);
        console.log("ICO ends at:", endTime);
        console.log("Hard cap (tokens):", HARD_CAP / 1e18);
        console.log("Soft cap (tokens):", SOFT_CAP / 1e18);
    }
}