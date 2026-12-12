// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

/// @notice A wallet owns independent version histories for its meeting agents.
/// The registry has no admin or custody role. It never receives the meeting text.
contract MemoryRegistry {
    error StaleVersion(uint64 supplied, uint64 current);
    error WrongRoot();
    error EmptyCommitment();
    error OperationUsed();

    event Anchored(
        address indexed owner, bytes32 indexed agent, bytes32 indexed operation,
        uint64 version, bytes32 root
    );
    event Approved(
        address indexed owner, bytes32 indexed agent, bytes32 indexed operation,
        uint64 version, bytes32 root, bytes32 digest
    );

    mapping(address => mapping(bytes32 => uint64)) public head;
    mapping(address => mapping(bytes32 => mapping(uint64 => bytes32))) public rootAt;
    mapping(address => mapping(bytes32 => bool)) public used;

    function append(bytes32 agent, uint64 parent, bytes32 root, bytes32 operation) external {
        uint64 current = head[msg.sender][agent];
        if (current != parent) revert StaleVersion(parent, current);
        if (root == bytes32(0)) revert EmptyCommitment();
        _consume(operation);
        uint64 version = current + 1;
        head[msg.sender][agent] = version;
        rootAt[msg.sender][agent][version] = root;
        emit Anchored(msg.sender, agent, operation, version, root);
    }

    function approve(
        bytes32 agent, uint64 version, bytes32 root, bytes32 operation, bytes32 digest
    ) external {
        uint64 current = head[msg.sender][agent];
        if (version != current) revert StaleVersion(version, current);
        if (version == 0 || rootAt[msg.sender][agent][version] != root) revert WrongRoot();
        if (digest == bytes32(0)) revert EmptyCommitment();
        _consume(operation);
        emit Approved(msg.sender, agent, operation, version, root, digest);
    }

    function _consume(bytes32 operation) private {
        if (operation == bytes32(0)) revert EmptyCommitment();
        if (used[msg.sender][operation]) revert OperationUsed();
        used[msg.sender][operation] = true;
    }
}
