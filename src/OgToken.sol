// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract OgToken is ERC20 {
    // we will decide the initial supply of the token when we deploy it
    constructor(uint256 initialSupply) ERC20("OgToken", "OGT") {
        _mint(msg.sender, initialSupply * 10 ** decimals());
    }
}
