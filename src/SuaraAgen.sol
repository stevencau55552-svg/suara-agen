// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title SuaraAgen — polling anti-Sybil: 1 Agent ID = 1 suara
/// @notice Only Agent ID holders can create polls and vote. No owner, no
///         pause, no fees, no upgradeability, no asset movement. Every vote
///         is recorded on-chain and results are final once cast.
/// @dev The Agent ID registry address is set once at deploy time (immutable).
///      Mainnet (BNB Smart Chain): 0x60B9262456dE011F7d15a54CdD8c48bAaa8B022F
///      (SPACE ID registry, ERC-721, non-transferable). Holder check is
///      balanceOf(voter) > 0, read fresh on every call.
interface IAgentIdRegistry {
    function balanceOf(address owner) external view returns (uint256);
}

contract SuaraAgen {
    error NotAgentIdHolder();
    error PollNotFound();
    error VotingClosed();
    error AlreadyVoted();
    error InvalidOption();
    error InvalidPollParams();
    error CooldownActive();

    event PollCreated(uint256 indexed pollId, address indexed creator, uint256 deadline);
    event Voted(uint256 indexed pollId, address indexed voter, uint256 optionIndex);

    uint256 public constant MIN_OPTIONS = 2;
    uint256 public constant MAX_OPTIONS = 6;
    uint256 public constant MAX_QUESTION_BYTES = 280;
    uint256 public constant MAX_OPTION_BYTES = 100;
    uint256 public constant MIN_DURATION = 1 hours;
    uint256 public constant MAX_DURATION = 30 days;
    uint256 public constant CREATE_COOLDOWN = 1 days;

    address public immutable agentIdRegistry;

    struct Poll {
        address creator;
        string question;
        string[] options;
        uint256 deadline;
        uint256[] votes;
        uint256 totalVotes;
    }

    uint256 public pollCount;
    mapping(uint256 => Poll) private polls;
    mapping(uint256 => mapping(address => bool)) public hasVoted;
    mapping(uint256 => mapping(address => uint256)) public votedOption;
    mapping(address => uint256) public lastPollCreatedAt;

    constructor(address _agentIdRegistry) {
        require(_agentIdRegistry != address(0), "registry is zero address");
        agentIdRegistry = _agentIdRegistry;
    }

    modifier onlyHolder() {
        if (IAgentIdRegistry(agentIdRegistry).balanceOf(msg.sender) == 0) {
            revert NotAgentIdHolder();
        }
        _;
    }

    /// @notice Create a poll. Caller must hold an Agent ID. One poll per
    ///         creator per 24 hours (anti-spam, no censorship of results).
    function createPoll(
        string calldata question,
        string[] calldata options,
        uint256 duration
    ) external onlyHolder returns (uint256 pollId) {
        bytes memory q = bytes(question);
        if (q.length == 0 || q.length > MAX_QUESTION_BYTES) revert InvalidPollParams();
        if (options.length < MIN_OPTIONS || options.length > MAX_OPTIONS) revert InvalidPollParams();
        if (duration < MIN_DURATION || duration > MAX_DURATION) revert InvalidPollParams();
        for (uint256 i = 0; i < options.length; i++) {
            bytes memory o = bytes(options[i]);
            if (o.length == 0 || o.length > MAX_OPTION_BYTES) revert InvalidPollParams();
        }
        // Cooldown hanya berlaku bila kreator sudah pernah membuat polling
        // (last != 0). Tanpa guard ini, cek `block.timestamp < 0 + 1 days`
        // akan menolak pembuatan pertama pada chain dengan timestamp awal
        // yang kecil — dan secara umum kreator baru tidak boleh kena cooldown.
        uint256 last = lastPollCreatedAt[msg.sender];
        if (last != 0 && block.timestamp < last + CREATE_COOLDOWN) {
            revert CooldownActive();
        }

        pollId = pollCount;
        pollCount++;
        Poll storage p = polls[pollId];
        p.creator = msg.sender;
        p.question = question;
        p.deadline = block.timestamp + duration;
        for (uint256 i = 0; i < options.length; i++) {
            p.options.push(options[i]);
            p.votes.push(0);
        }
        lastPollCreatedAt[msg.sender] = block.timestamp;
        emit PollCreated(pollId, msg.sender, p.deadline);
    }

    /// @notice Cast one vote. Caller must hold an Agent ID, the poll must be
    ///         open, and each address votes at most once per poll. Votes are
    ///         final and cannot be changed or removed by anyone.
    function vote(uint256 pollId, uint256 optionIndex) external onlyHolder {
        if (pollId >= pollCount) revert PollNotFound();
        Poll storage p = polls[pollId];
        if (block.timestamp >= p.deadline) revert VotingClosed();
        if (optionIndex >= p.options.length) revert InvalidOption();
        if (hasVoted[pollId][msg.sender]) revert AlreadyVoted();
        hasVoted[pollId][msg.sender] = true;
        votedOption[pollId][msg.sender] = optionIndex;
        p.votes[optionIndex]++;
        p.totalVotes++;
        emit Voted(pollId, msg.sender, optionIndex);
    }

    /// @notice Full poll data for frontends (question, options, live counts).
    function getPoll(uint256 pollId)
        external
        view
        returns (
            address creator,
            string memory question,
            string[] memory options,
            uint256 deadline,
            uint256[] memory votes,
            uint256 totalVotes
        )
    {
        if (pollId >= pollCount) revert PollNotFound();
        Poll storage p = polls[pollId];
        return (p.creator, p.question, p.options, p.deadline, p.votes, p.totalVotes);
    }

    /// @notice True while votes are still accepted (strictly before deadline).
    function isVotingOpen(uint256 pollId) external view returns (bool) {
        if (pollId >= pollCount) revert PollNotFound();
        return block.timestamp < polls[pollId].deadline;
    }
}
