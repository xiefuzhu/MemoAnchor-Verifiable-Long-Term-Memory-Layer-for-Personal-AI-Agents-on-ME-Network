// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import "./MemoryRegistry.sol";

/// @dev Constructor-only eth_call probe. No storage survives an RPC simulation.
/// Returns ABI-encoded evidence instead of deploying a runtime for this helper.
contract RegistryRehearsal {
    constructor() {
        MemoryRegistry registry = new MemoryRegistry();
        bytes32 agent = keccak256("release-demo");
        bytes32 v2 = keccak256("sample-rule-set-2");
        bytes32 v3 = keccak256("sample-rule-set-3");
        registry.append(agent, 0, keccak256("sample-rule-set-1"), keccak256("append-1"));
        registry.append(agent, 1, v2, keccak256("append-2"));
        registry.append(agent, 2, v3, keccak256("append-3"));
        bytes32 op = keccak256("new-preview");
        bytes memory stale;
        try registry.approve(agent, 2, v2, keccak256("old-preview"), keccak256("old-content")) {
            revert("Old preview unexpectedly accepted");
        } catch (bytes memory reason) { stale = reason; }
        registry.approve(agent, 3, v3, op, keccak256("new-content"));
        bytes memory result = abi.encode(
            address(registry).codehash, registry.head(address(this), agent),
            registry.rootAt(address(this), agent, 2) == v2,
            stale, registry.used(address(this), op)
        );
        assembly { return(add(result, 32), mload(result)) }
    }
}
