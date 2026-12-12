// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import "./MemoryRegistry.sol";

/// @dev Run only as the creation payload of eth_call. Uses the existing registry.
/// The temporary caller owns the simulated history. No wallet is impersonated.
contract LiveRehearsal {
    constructor(MemoryRegistry registry, bytes32[3] memory roots, bytes32 oldDigest, bytes32 newDigest) {
        bytes32 agent = keccak256("release-demo");
        for (uint64 i; i < 3; i++) {
            registry.append(agent, i, roots[i], keccak256(abi.encode(agent, i)));
        }
        bytes memory stale;
        try registry.approve(agent, 2, roots[1], keccak256("old-preview"), oldDigest) {
            revert("An old preview unexpectedly passed");
        } catch (bytes memory reason) {
            stale = reason;
        }
        bytes32 op = keccak256("new-preview");
        try registry.approve(agent, 3, roots[1], op, newDigest) {
            revert("A substituted root unexpectedly passed");
        } catch (bytes memory reason) {
            require(bytes4(reason) == MemoryRegistry.WrongRoot.selector, "Wrong error for substituted root");
        }
        registry.approve(agent, 3, roots[2], op, newDigest);
        try registry.approve(agent, 3, roots[2], op, newDigest) {
            revert("An approval was replayed");
        } catch (bytes memory reason) {
            require(bytes4(reason) == MemoryRegistry.OperationUsed.selector, "Wrong replay error");
        }
        bytes memory result = abi.encode(
            address(registry).codehash, registry.head(address(this), agent),
            registry.rootAt(address(this), agent, 2) == roots[1],
            stale, registry.used(address(this), op), address(this)
        );
        assembly { return(add(result, 32), mload(result)) }
    }
}
