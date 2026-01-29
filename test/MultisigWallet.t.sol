// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test, console2} from "forge-std/Test.sol";
import {MultisigWallet} from "../src/MultisigWallet.sol";

contract MultisigWalletTest is Test {
    MultisigWallet public wallet;
    
    address public owner1 = address(0x1);
    address public owner2 = address(0x2);
    address public owner3 = address(0x3);
    address public nonOwner = address(0x999);
    address public recipient = address(0x888);
    
    address[] public owners;

    event Deposit(address indexed sender, uint256 amount, uint256 balance);
    event SubmitTransaction(
        address indexed owner,
        uint256 indexed txIndex,
        address indexed to,
        uint256 value,
        bytes data
    );
    event ConfirmTransaction(address indexed owner, uint256 indexed txIndex);
    event RevokeConfirmation(address indexed owner, uint256 indexed txIndex);
    event ExecuteTransaction(address indexed owner, uint256 indexed txIndex);
    event OwnerAdded(address indexed owner);
    event OwnerRemoved(address indexed owner);
    event RequirementChanged(uint256 required);

    function setUp() public {
        owners.push(owner1);
        owners.push(owner2);
        owners.push(owner3);
        
        wallet = new MultisigWallet(owners, 2); // 2-of-3 multisig
        
        // Fund the wallet
        vm.deal(address(wallet), 100 ether);
    }

    /*//////////////////////////////////////////////////////////////
                           CONSTRUCTOR TESTS
    //////////////////////////////////////////////////////////////*/

    function test_ConstructorSetsOwners() public view {
        assertEq(wallet.owners(0), owner1);
        assertEq(wallet.owners(1), owner2);
        assertEq(wallet.owners(2), owner3);
        assertTrue(wallet.isOwner(owner1));
        assertTrue(wallet.isOwner(owner2));
        assertTrue(wallet.isOwner(owner3));
    }

    function test_ConstructorSetsRequired() public view {
        assertEq(wallet.required(), 2);
    }

    function test_RevertIf_EmptyOwners() public {
        address[] memory empty = new address[](0);
        vm.expectRevert(MultisigWallet.InvalidOwner.selector);
        new MultisigWallet(empty, 1);
    }

    function test_RevertIf_ZeroRequired() public {
        vm.expectRevert(MultisigWallet.InvalidRequirement.selector);
        new MultisigWallet(owners, 0);
    }

    function test_RevertIf_RequiredExceedsOwners() public {
        vm.expectRevert(MultisigWallet.InvalidRequirement.selector);
        new MultisigWallet(owners, 4);
    }

    function test_RevertIf_DuplicateOwner() public {
        address[] memory dupes = new address[](3);
        dupes[0] = owner1;
        dupes[1] = owner2;
        dupes[2] = owner1; // duplicate
        
        vm.expectRevert(MultisigWallet.OwnerAlreadyExists.selector);
        new MultisigWallet(dupes, 2);
    }

    function test_RevertIf_ZeroAddressOwner() public {
        address[] memory withZero = new address[](2);
        withZero[0] = owner1;
        withZero[1] = address(0);
        
        vm.expectRevert(MultisigWallet.InvalidOwner.selector);
        new MultisigWallet(withZero, 1);
    }

    /*//////////////////////////////////////////////////////////////
                              DEPOSIT TESTS
    //////////////////////////////////////////////////////////////*/

    function test_ReceiveETH() public {
        uint256 balanceBefore = address(wallet).balance;
        
        vm.expectEmit(true, false, false, true);
        emit Deposit(address(this), 1 ether, balanceBefore + 1 ether);
        
        (bool success,) = address(wallet).call{value: 1 ether}("");
        assertTrue(success);
        assertEq(address(wallet).balance, balanceBefore + 1 ether);
    }

    /*//////////////////////////////////////////////////////////////
                         SUBMIT TRANSACTION TESTS
    //////////////////////////////////////////////////////////////*/

    function test_SubmitTransaction() public {
        vm.prank(owner1);
        
        vm.expectEmit(true, true, true, true);
        emit SubmitTransaction(owner1, 0, recipient, 1 ether, "");
        
        uint256 txIndex = wallet.submitTransaction(recipient, 1 ether, "");
        assertEq(txIndex, 0);
        
        (address to, uint256 value, bytes memory data, bool executed, uint256 confirmations) = 
            wallet.getTransaction(0);
            
        assertEq(to, recipient);
        assertEq(value, 1 ether);
        assertEq(data, "");
        assertFalse(executed);
        assertEq(confirmations, 0);
    }

    function test_SubmitTransactionWithData() public {
        bytes memory callData = abi.encodeWithSignature("transfer(address,uint256)", recipient, 100);
        
        vm.prank(owner1);
        wallet.submitTransaction(recipient, 0, callData);
        
        (,, bytes memory data,,) = wallet.getTransaction(0);
        assertEq(data, callData);
    }

    function test_RevertIf_NonOwnerSubmits() public {
        vm.prank(nonOwner);
        vm.expectRevert(MultisigWallet.NotOwner.selector);
        wallet.submitTransaction(recipient, 1 ether, "");
    }

    /*//////////////////////////////////////////////////////////////
                        CONFIRM TRANSACTION TESTS
    //////////////////////////////////////////////////////////////*/

    function test_ConfirmTransaction() public {
        vm.prank(owner1);
        wallet.submitTransaction(recipient, 1 ether, "");
        
        vm.prank(owner1);
        vm.expectEmit(true, true, false, true);
        emit ConfirmTransaction(owner1, 0);
        wallet.confirmTransaction(0);
        
        assertTrue(wallet.isConfirmed(0, owner1));
        (,,,, uint256 confirmations) = wallet.getTransaction(0);
        assertEq(confirmations, 1);
    }

    function test_MultipleConfirmations() public {
        vm.prank(owner1);
        wallet.submitTransaction(recipient, 1 ether, "");
        
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        
        vm.prank(owner2);
        wallet.confirmTransaction(0);
        
        (,,,, uint256 confirmations) = wallet.getTransaction(0);
        assertEq(confirmations, 2);
        assertTrue(wallet.isConfirmed(0, owner1));
        assertTrue(wallet.isConfirmed(0, owner2));
    }

    function test_RevertIf_NonOwnerConfirms() public {
        vm.prank(owner1);
        wallet.submitTransaction(recipient, 1 ether, "");
        
        vm.prank(nonOwner);
        vm.expectRevert(MultisigWallet.NotOwner.selector);
        wallet.confirmTransaction(0);
    }

    function test_RevertIf_ConfirmNonexistent() public {
        vm.prank(owner1);
        vm.expectRevert(MultisigWallet.TxDoesNotExist.selector);
        wallet.confirmTransaction(0);
    }

    function test_RevertIf_DoubleConfirm() public {
        vm.prank(owner1);
        wallet.submitTransaction(recipient, 1 ether, "");
        
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        
        vm.prank(owner1);
        vm.expectRevert(MultisigWallet.TxAlreadyConfirmed.selector);
        wallet.confirmTransaction(0);
    }

    /*//////////////////////////////////////////////////////////////
                        EXECUTE TRANSACTION TESTS
    //////////////////////////////////////////////////////////////*/

    function test_ExecuteTransaction() public {
        vm.prank(owner1);
        wallet.submitTransaction(recipient, 1 ether, "");
        
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        vm.prank(owner2);
        wallet.confirmTransaction(0);
        
        uint256 recipientBalanceBefore = recipient.balance;
        
        vm.prank(owner1);
        vm.expectEmit(true, true, false, true);
        emit ExecuteTransaction(owner1, 0);
        wallet.executeTransaction(0);
        
        assertEq(recipient.balance, recipientBalanceBefore + 1 ether);
        
        (,,, bool executed,) = wallet.getTransaction(0);
        assertTrue(executed);
    }

    function test_RevertIf_ExecuteWithoutEnoughConfirmations() public {
        vm.prank(owner1);
        wallet.submitTransaction(recipient, 1 ether, "");
        
        vm.prank(owner1);
        wallet.confirmTransaction(0); // Only 1 confirmation, need 2
        
        vm.prank(owner1);
        vm.expectRevert(MultisigWallet.NotEnoughConfirmations.selector);
        wallet.executeTransaction(0);
    }

    function test_RevertIf_ExecuteNonexistent() public {
        vm.prank(owner1);
        vm.expectRevert(MultisigWallet.TxDoesNotExist.selector);
        wallet.executeTransaction(0);
    }

    function test_RevertIf_ExecuteAlreadyExecuted() public {
        vm.prank(owner1);
        wallet.submitTransaction(recipient, 1 ether, "");
        
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        vm.prank(owner2);
        wallet.confirmTransaction(0);
        
        vm.prank(owner1);
        wallet.executeTransaction(0);
        
        vm.prank(owner1);
        vm.expectRevert(MultisigWallet.TxAlreadyExecuted.selector);
        wallet.executeTransaction(0);
    }

    function test_RevertIf_NonOwnerExecutes() public {
        vm.prank(owner1);
        wallet.submitTransaction(recipient, 1 ether, "");
        
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        vm.prank(owner2);
        wallet.confirmTransaction(0);
        
        vm.prank(nonOwner);
        vm.expectRevert(MultisigWallet.NotOwner.selector);
        wallet.executeTransaction(0);
    }

    /*//////////////////////////////////////////////////////////////
                       REVOKE CONFIRMATION TESTS
    //////////////////////////////////////////////////////////////*/

    function test_RevokeConfirmation() public {
        vm.prank(owner1);
        wallet.submitTransaction(recipient, 1 ether, "");
        
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        
        (,,,, uint256 confirmationsBefore) = wallet.getTransaction(0);
        assertEq(confirmationsBefore, 1);
        
        vm.prank(owner1);
        vm.expectEmit(true, true, false, true);
        emit RevokeConfirmation(owner1, 0);
        wallet.revokeConfirmation(0);
        
        (,,,, uint256 confirmationsAfter) = wallet.getTransaction(0);
        assertEq(confirmationsAfter, 0);
        assertFalse(wallet.isConfirmed(0, owner1));
    }

    function test_RevertIf_RevokeNonexistent() public {
        vm.prank(owner1);
        vm.expectRevert(MultisigWallet.TxDoesNotExist.selector);
        wallet.revokeConfirmation(0);
    }

    function test_RevertIf_RevokeNotConfirmed() public {
        vm.prank(owner1);
        wallet.submitTransaction(recipient, 1 ether, "");
        
        vm.prank(owner1);
        vm.expectRevert(MultisigWallet.TxNotConfirmed.selector);
        wallet.revokeConfirmation(0);
    }

    function test_RevertIf_RevokeExecuted() public {
        vm.prank(owner1);
        wallet.submitTransaction(recipient, 1 ether, "");
        
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        vm.prank(owner2);
        wallet.confirmTransaction(0);
        
        vm.prank(owner1);
        wallet.executeTransaction(0);
        
        vm.prank(owner1);
        vm.expectRevert(MultisigWallet.TxAlreadyExecuted.selector);
        wallet.revokeConfirmation(0);
    }

    /*//////////////////////////////////////////////////////////////
                        OWNER MANAGEMENT TESTS
    //////////////////////////////////////////////////////////////*/

    function test_AddOwner() public {
        address newOwner = address(0x777);
        bytes memory data = abi.encodeWithSelector(MultisigWallet.addOwner.selector, newOwner);
        
        // Submit and confirm through multisig
        vm.prank(owner1);
        wallet.submitTransaction(address(wallet), 0, data);
        
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        vm.prank(owner2);
        wallet.confirmTransaction(0);
        
        vm.prank(owner1);
        vm.expectEmit(true, false, false, true);
        emit OwnerAdded(newOwner);
        wallet.executeTransaction(0);
        
        assertTrue(wallet.isOwner(newOwner));
        address[] memory allOwners = wallet.getOwners();
        assertEq(allOwners.length, 4);
    }

    function test_RemoveOwner() public {
        bytes memory data = abi.encodeWithSelector(MultisigWallet.removeOwner.selector, owner3);
        
        vm.prank(owner1);
        wallet.submitTransaction(address(wallet), 0, data);
        
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        vm.prank(owner2);
        wallet.confirmTransaction(0);
        
        vm.prank(owner1);
        vm.expectEmit(true, false, false, true);
        emit OwnerRemoved(owner3);
        wallet.executeTransaction(0);
        
        assertFalse(wallet.isOwner(owner3));
        address[] memory allOwners = wallet.getOwners();
        assertEq(allOwners.length, 2);
    }

    function test_RevertIf_RemoveBelowRequired() public {
        // First change required to 3
        bytes memory changeReqData = abi.encodeWithSelector(MultisigWallet.changeRequirement.selector, 3);
        vm.prank(owner1);
        wallet.submitTransaction(address(wallet), 0, changeReqData);
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        vm.prank(owner2);
        wallet.confirmTransaction(0);
        vm.prank(owner1);
        wallet.executeTransaction(0);
        
        // Now try to remove an owner (would go below required)
        bytes memory removeData = abi.encodeWithSelector(MultisigWallet.removeOwner.selector, owner3);
        vm.prank(owner1);
        wallet.submitTransaction(address(wallet), 0, removeData);
        vm.prank(owner1);
        wallet.confirmTransaction(1);
        vm.prank(owner2);
        wallet.confirmTransaction(1);
        vm.prank(owner3);
        wallet.confirmTransaction(1);
        
        vm.prank(owner1);
        vm.expectRevert(); // Will fail due to CannotRemoveBelowRequired
        wallet.executeTransaction(1);
    }

    function test_ReplaceOwner() public {
        address newOwner = address(0x777);
        bytes memory data = abi.encodeWithSelector(
            MultisigWallet.replaceOwner.selector, 
            owner3, 
            newOwner
        );
        
        vm.prank(owner1);
        wallet.submitTransaction(address(wallet), 0, data);
        
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        vm.prank(owner2);
        wallet.confirmTransaction(0);
        
        vm.prank(owner1);
        wallet.executeTransaction(0);
        
        assertFalse(wallet.isOwner(owner3));
        assertTrue(wallet.isOwner(newOwner));
    }

    function test_ChangeRequirement() public {
        bytes memory data = abi.encodeWithSelector(MultisigWallet.changeRequirement.selector, 3);
        
        vm.prank(owner1);
        wallet.submitTransaction(address(wallet), 0, data);
        
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        vm.prank(owner2);
        wallet.confirmTransaction(0);
        
        vm.prank(owner1);
        vm.expectEmit(false, false, false, true);
        emit RequirementChanged(3);
        wallet.executeTransaction(0);
        
        assertEq(wallet.required(), 3);
    }

    function test_RevertIf_DirectOwnerManagement() public {
        // Try to call addOwner directly (not through multisig)
        vm.prank(owner1);
        vm.expectRevert(MultisigWallet.NotOwner.selector);
        wallet.addOwner(address(0x777));
    }

    /*//////////////////////////////////////////////////////////////
                          VIEW FUNCTION TESTS
    //////////////////////////////////////////////////////////////*/

    function test_GetOwners() public view {
        address[] memory allOwners = wallet.getOwners();
        assertEq(allOwners.length, 3);
        assertEq(allOwners[0], owner1);
        assertEq(allOwners[1], owner2);
        assertEq(allOwners[2], owner3);
    }

    function test_GetTransactionCount() public {
        assertEq(wallet.getTransactionCount(), 0);
        
        vm.prank(owner1);
        wallet.submitTransaction(recipient, 1 ether, "");
        assertEq(wallet.getTransactionCount(), 1);
        
        vm.prank(owner1);
        wallet.submitTransaction(recipient, 2 ether, "");
        assertEq(wallet.getTransactionCount(), 2);
    }

    function test_GetPendingTransactions() public {
        // Submit 3 transactions
        vm.startPrank(owner1);
        wallet.submitTransaction(recipient, 1 ether, "");
        wallet.submitTransaction(recipient, 2 ether, "");
        wallet.submitTransaction(recipient, 3 ether, "");
        vm.stopPrank();
        
        uint256[] memory pending = wallet.getPendingTransactions();
        assertEq(pending.length, 3);
        
        // Execute first one
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        vm.prank(owner2);
        wallet.confirmTransaction(0);
        vm.prank(owner1);
        wallet.executeTransaction(0);
        
        pending = wallet.getPendingTransactions();
        assertEq(pending.length, 2);
        assertEq(pending[0], 1);
        assertEq(pending[1], 2);
    }

    function test_IsReadyToExecute() public {
        vm.prank(owner1);
        wallet.submitTransaction(recipient, 1 ether, "");
        
        assertFalse(wallet.isReadyToExecute(0)); // 0 confirmations
        
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        assertFalse(wallet.isReadyToExecute(0)); // 1 confirmation
        
        vm.prank(owner2);
        wallet.confirmTransaction(0);
        assertTrue(wallet.isReadyToExecute(0)); // 2 confirmations (required)
        
        vm.prank(owner1);
        wallet.executeTransaction(0);
        assertFalse(wallet.isReadyToExecute(0)); // Already executed
    }

    function test_GetConfirmations() public {
        vm.prank(owner1);
        wallet.submitTransaction(recipient, 1 ether, "");
        
        address[] memory confirmers = wallet.getConfirmations(0);
        assertEq(confirmers.length, 0);
        
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        confirmers = wallet.getConfirmations(0);
        assertEq(confirmers.length, 1);
        assertEq(confirmers[0], owner1);
        
        vm.prank(owner2);
        wallet.confirmTransaction(0);
        confirmers = wallet.getConfirmations(0);
        assertEq(confirmers.length, 2);
    }

    function test_GetConfirmations_NonexistentTx() public view {
        address[] memory confirmers = wallet.getConfirmations(999);
        assertEq(confirmers.length, 0);
    }

    /*//////////////////////////////////////////////////////////////
                          INTEGRATION TESTS
    //////////////////////////////////////////////////////////////*/

    function test_FullWorkflow() public {
        // 1. Deposit ETH
        vm.deal(address(this), 10 ether);
        (bool success,) = address(wallet).call{value: 5 ether}("");
        assertTrue(success);
        
        // 2. Submit transaction
        vm.prank(owner1);
        uint256 txIndex = wallet.submitTransaction(recipient, 3 ether, "");
        
        // 3. First owner confirms
        vm.prank(owner1);
        wallet.confirmTransaction(txIndex);
        
        // 4. Check not ready yet
        assertFalse(wallet.isReadyToExecute(txIndex));
        
        // 5. Second owner confirms
        vm.prank(owner2);
        wallet.confirmTransaction(txIndex);
        
        // 6. Now ready
        assertTrue(wallet.isReadyToExecute(txIndex));
        
        // 7. Execute
        uint256 recipientBalanceBefore = recipient.balance;
        vm.prank(owner3);
        wallet.executeTransaction(txIndex);
        
        // 8. Verify
        assertEq(recipient.balance, recipientBalanceBefore + 3 ether);
        (,,, bool executed,) = wallet.getTransaction(txIndex);
        assertTrue(executed);
    }

    function test_ContractCall() public {
        // Deploy a simple counter contract
        MockCounter counter = new MockCounter();
        
        bytes memory data = abi.encodeWithSignature("increment()");
        
        vm.prank(owner1);
        wallet.submitTransaction(address(counter), 0, data);
        
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        vm.prank(owner2);
        wallet.confirmTransaction(0);
        
        assertEq(counter.count(), 0);
        
        vm.prank(owner1);
        wallet.executeTransaction(0);
        
        assertEq(counter.count(), 1);
    }

    function test_FailedTransactionReverts() public {
        // Deploy a contract that always reverts
        RevertingContract reverter = new RevertingContract();
        
        bytes memory data = abi.encodeWithSignature("fail()");
        
        vm.prank(owner1);
        wallet.submitTransaction(address(reverter), 0, data);
        
        vm.prank(owner1);
        wallet.confirmTransaction(0);
        vm.prank(owner2);
        wallet.confirmTransaction(0);
        
        vm.prank(owner1);
        vm.expectRevert(MultisigWallet.TxFailed.selector);
        wallet.executeTransaction(0);
        
        // Transaction should still be unexecuted
        (,,, bool executed,) = wallet.getTransaction(0);
        assertFalse(executed);
    }

    /*//////////////////////////////////////////////////////////////
                              FUZZ TESTS
    //////////////////////////////////////////////////////////////*/

    function testFuzz_Deposit(uint96 amount) public {
        vm.assume(amount > 0);
        vm.deal(address(this), amount);
        
        uint256 balanceBefore = address(wallet).balance;
        (bool success,) = address(wallet).call{value: amount}("");
        assertTrue(success);
        assertEq(address(wallet).balance, balanceBefore + amount);
    }

    function testFuzz_MultipleTransactions(uint8 numTx) public {
        vm.assume(numTx > 0 && numTx <= 20);
        
        for (uint256 i = 0; i < numTx; i++) {
            vm.prank(owner1);
            wallet.submitTransaction(recipient, 0.1 ether, "");
        }
        
        assertEq(wallet.getTransactionCount(), numTx);
    }
}

// Helper contracts for testing
contract MockCounter {
    uint256 public count;
    
    function increment() external {
        count++;
    }
}

contract RevertingContract {
    function fail() external pure {
        revert("Always fails");
    }
}
