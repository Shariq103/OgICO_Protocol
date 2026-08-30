// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {OgToken} from "../src/OgToken.sol";

contract OgTokenTest is Test {
    OgToken public ogToken;

    function setUp() public {
        ogToken = new OgToken(100000);
    }

    function testInitialSupply() public view {
        uint256 initialSupply = 100000 * 10 ** ogToken.decimals();
        assertEq(ogToken.totalSupply(), initialSupply);
    }
}
