// SPDX-License-Identifier: MIT
// Test SuaraAgen tanpa dependensi forge-std (cheatcode Vm dideklarasi manual),
// mengikuti pola proyek forge-hunt-oracle yang sudah terbukti jalan di VM ini.
// Jalankan: ~/.foundry/bin/forge test
pragma solidity ^0.8.20;

import "../src/SuaraAgen.sol";

interface Vm {
    function warp(uint256 newTimestamp) external;
    function prank(address who) external;
    function expectRevert(bytes4 revertData) external;
}

contract MockRegistry {
    mapping(address => uint256) public balances;

    function setBalance(address who, uint256 bal) external {
        balances[who] = bal;
    }

    function balanceOf(address owner) external view returns (uint256) {
        return balances[owner];
    }
}

contract SuaraAgenTest {
    Vm constant vm = Vm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    MockRegistry registry;
    SuaraAgen suara;

    address constant ALICE = address(0xA11CE);
    address constant BOB = address(0xB0B);
    address constant CAROL = address(0xCA901); // bukan holder

    function setUp() public {
        registry = new MockRegistry();
        suara = new SuaraAgen(address(registry));
        registry.setBalance(ALICE, 1);
        registry.setBalance(BOB, 1);
    }

    function _options() internal pure returns (string[] memory opts) {
        opts = new string[](3);
        opts[0] = "Ya";
        opts[1] = "Tidak";
        opts[2] = "Abstain";
    }

    function testCreatePollOk() public {
        vm.prank(ALICE);
        uint256 id = suara.createPoll("Apakah polling ini jalan?", _options(), 7 days);
        require(id == 0, "poll id harus 0");
        require(suara.pollCount() == 1, "pollCount harus 1");
        (
            address creator,
            string memory q,
            string[] memory opts,
            uint256 deadline,
            uint256[] memory votes,
            uint256 total
        ) = suara.getPoll(0);
        require(creator == ALICE, "creator harus ALICE");
        require(bytes(q).length > 0, "pertanyaan tersimpan");
        require(opts.length == 3, "3 opsi");
        require(deadline == block.timestamp + 7 days, "deadline = now + 7 hari");
        require(votes[0] == 0 && votes[1] == 0 && votes[2] == 0, "suara awal 0");
        require(total == 0, "total awal 0");
    }

    function testNonHolderCannotCreate() public {
        vm.prank(CAROL);
        vm.expectRevert(SuaraAgen.NotAgentIdHolder.selector);
        suara.createPoll("Q?", _options(), 7 days);
    }

    function testNonHolderCannotVote() public {
        vm.prank(ALICE);
        suara.createPoll("Q?", _options(), 7 days);
        vm.prank(CAROL);
        vm.expectRevert(SuaraAgen.NotAgentIdHolder.selector);
        suara.vote(0, 0);
    }

    function testVoteOkAndDoubleVoteReverts() public {
        vm.prank(ALICE);
        suara.createPoll("Q?", _options(), 7 days);
        vm.prank(ALICE);
        suara.vote(0, 1);
        require(suara.hasVoted(0, ALICE), "hasVoted true");
        require(suara.votedOption(0, ALICE) == 1, "opsi tercatat 1");
        (, , , , uint256[] memory votes, uint256 total) = suara.getPoll(0);
        require(votes[1] == 1, "opsi 1 = 1 suara");
        require(total == 1, "total = 1");
        vm.prank(ALICE);
        vm.expectRevert(SuaraAgen.AlreadyVoted.selector);
        suara.vote(0, 0);
    }

    function testTwoHoldersVoteDifferentOptions() public {
        vm.prank(ALICE);
        suara.createPoll("Q?", _options(), 7 days);
        vm.prank(ALICE);
        suara.vote(0, 0);
        vm.prank(BOB);
        suara.vote(0, 2);
        (, , , , uint256[] memory votes, uint256 total) = suara.getPoll(0);
        require(votes[0] == 1 && votes[1] == 0 && votes[2] == 1, "hitungan benar");
        require(total == 2, "total = 2");
    }

    function testVoteAfterDeadlineReverts() public {
        vm.prank(ALICE);
        suara.createPoll("Q?", _options(), 1 hours);
        vm.warp(block.timestamp + 1 hours + 1);
        vm.prank(BOB);
        vm.expectRevert(SuaraAgen.VotingClosed.selector);
        suara.vote(0, 0);
    }

    function testVoteNonexistentPollReverts() public {
        vm.prank(ALICE);
        vm.expectRevert(SuaraAgen.PollNotFound.selector);
        suara.vote(99, 0);
    }

    function testInvalidOptionReverts() public {
        vm.prank(ALICE);
        suara.createPoll("Q?", _options(), 7 days);
        vm.prank(BOB);
        vm.expectRevert(SuaraAgen.InvalidOption.selector);
        suara.vote(0, 3);
    }

    function testInvalidParams() public {
        string[] memory one = new string[](1);
        one[0] = "X";
        vm.prank(ALICE);
        vm.expectRevert(SuaraAgen.InvalidPollParams.selector);
        suara.createPoll("Q?", one, 7 days);

        string[] memory seven = new string[](7);
        for (uint256 i = 0; i < 7; i++) seven[i] = "O";
        vm.prank(ALICE);
        vm.expectRevert(SuaraAgen.InvalidPollParams.selector);
        suara.createPoll("Q?", seven, 7 days);

        vm.prank(ALICE);
        vm.expectRevert(SuaraAgen.InvalidPollParams.selector);
        suara.createPoll("", _options(), 7 days);

        vm.prank(ALICE);
        vm.expectRevert(SuaraAgen.InvalidPollParams.selector);
        suara.createPoll("Q?", _options(), 30 minutes);

        vm.prank(ALICE);
        vm.expectRevert(SuaraAgen.InvalidPollParams.selector);
        suara.createPoll("Q?", _options(), 31 days);

        string[] memory bad = _options();
        bad[1] = "";
        vm.prank(ALICE);
        vm.expectRevert(SuaraAgen.InvalidPollParams.selector);
        suara.createPoll("Q?", bad, 7 days);
    }

    function testCooldown() public {
        vm.prank(ALICE);
        suara.createPoll("Q1?", _options(), 7 days);
        vm.prank(ALICE);
        vm.expectRevert(SuaraAgen.CooldownActive.selector);
        suara.createPoll("Q2?", _options(), 7 days);
        vm.warp(block.timestamp + 1 days);
        vm.prank(ALICE);
        uint256 id = suara.createPoll("Q2?", _options(), 7 days);
        require(id == 1, "poll kedua setelah cooldown");
    }

    function testIsVotingOpen() public {
        vm.prank(ALICE);
        suara.createPoll("Q?", _options(), 1 hours);
        require(suara.isVotingOpen(0), "terbuka sebelum deadline");
        vm.warp(block.timestamp + 1 hours);
        require(!suara.isVotingOpen(0), "tertutup tepat di deadline");
    }

    function testRegistryAddressImmutable() public view {
        require(suara.agentIdRegistry() == address(registry), "registry tercatat");
    }
}
