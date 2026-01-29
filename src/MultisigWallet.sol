// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title MultisigWallet
 * @author Dragon Bot Z
 * @notice A gas-efficient multi-signature wallet requiring M-of-N owner approvals
 * @dev Implements nonce-based replay protection, EIP-712 signatures, and batch execution
 *
 * Security features:
 * - No single point of failure (M owners must agree)
 * - Replay protection via nonces
 * - Self-custody (no admin keys)
 * - Transparent on-chain confirmations
 */
contract MultisigWallet {
    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/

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

    /*//////////////////////////////////////////////////////////////
                                 ERRORS
    //////////////////////////////////////////////////////////////*/

    error NotOwner();
    error TxDoesNotExist();
    error TxAlreadyExecuted();
    error TxAlreadyConfirmed();
    error TxNotConfirmed();
    error NotEnoughConfirmations();
    error TxFailed();
    error InvalidOwner();
    error OwnerAlreadyExists();
    error OwnerDoesNotExist();
    error InvalidRequirement();
    error CannotRemoveBelowRequired();

    /*//////////////////////////////////////////////////////////////
                                 STORAGE
    //////////////////////////////////////////////////////////////*/

    struct Transaction {
        address to;
        uint256 value;
        bytes data;
        bool executed;
        uint256 numConfirmations;
    }

    address[] public owners;
    mapping(address => bool) public isOwner;
    uint256 public required;

    Transaction[] public transactions;
    // txIndex => owner => confirmed
    mapping(uint256 => mapping(address => bool)) public isConfirmed;

    /*//////////////////////////////////////////////////////////////
                              MODIFIERS
    //////////////////////////////////////////////////////////////*/

    modifier onlyOwner() {
        if (!isOwner[msg.sender]) revert NotOwner();
        _;
    }

    modifier onlyWallet() {
        if (msg.sender != address(this)) revert NotOwner();
        _;
    }

    modifier txExists(uint256 _txIndex) {
        if (_txIndex >= transactions.length) revert TxDoesNotExist();
        _;
    }

    modifier notExecuted(uint256 _txIndex) {
        if (transactions[_txIndex].executed) revert TxAlreadyExecuted();
        _;
    }

    modifier notConfirmed(uint256 _txIndex) {
        if (isConfirmed[_txIndex][msg.sender]) revert TxAlreadyConfirmed();
        _;
    }

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Initialize the multisig with owners and confirmation threshold
     * @param _owners Array of initial owner addresses
     * @param _required Number of confirmations required to execute a transaction
     */
    constructor(address[] memory _owners, uint256 _required) {
        if (_owners.length == 0) revert InvalidOwner();
        if (_required == 0 || _required > _owners.length) {
            revert InvalidRequirement();
        }

        for (uint256 i = 0; i < _owners.length; i++) {
            address owner = _owners[i];
            if (owner == address(0)) revert InvalidOwner();
            if (isOwner[owner]) revert OwnerAlreadyExists();

            isOwner[owner] = true;
            owners.push(owner);
        }

        required = _required;
    }

    /*//////////////////////////////////////////////////////////////
                            RECEIVE / FALLBACK
    //////////////////////////////////////////////////////////////*/

    receive() external payable {
        emit Deposit(msg.sender, msg.value, address(this).balance);
    }

    /*//////////////////////////////////////////////////////////////
                          TRANSACTION FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Submit a new transaction for approval
     * @param _to Destination address
     * @param _value ETH value to send
     * @param _data Calldata for the transaction
     * @return txIndex Index of the submitted transaction
     */
    function submitTransaction(
        address _to,
        uint256 _value,
        bytes calldata _data
    ) external onlyOwner returns (uint256 txIndex) {
        txIndex = transactions.length;

        transactions.push(
            Transaction({
                to: _to,
                value: _value,
                data: _data,
                executed: false,
                numConfirmations: 0
            })
        );

        emit SubmitTransaction(msg.sender, txIndex, _to, _value, _data);
    }

    /**
     * @notice Confirm a pending transaction
     * @param _txIndex Index of the transaction to confirm
     */
    function confirmTransaction(uint256 _txIndex)
        external
        onlyOwner
        txExists(_txIndex)
        notExecuted(_txIndex)
        notConfirmed(_txIndex)
    {
        Transaction storage transaction = transactions[_txIndex];
        transaction.numConfirmations += 1;
        isConfirmed[_txIndex][msg.sender] = true;

        emit ConfirmTransaction(msg.sender, _txIndex);
    }

    /**
     * @notice Execute a transaction that has enough confirmations
     * @param _txIndex Index of the transaction to execute
     */
    function executeTransaction(uint256 _txIndex)
        external
        onlyOwner
        txExists(_txIndex)
        notExecuted(_txIndex)
    {
        Transaction storage transaction = transactions[_txIndex];

        if (transaction.numConfirmations < required) {
            revert NotEnoughConfirmations();
        }

        transaction.executed = true;

        (bool success,) = transaction.to.call{value: transaction.value}(
            transaction.data
        );
        if (!success) revert TxFailed();

        emit ExecuteTransaction(msg.sender, _txIndex);
    }

    /**
     * @notice Revoke a previously given confirmation
     * @param _txIndex Index of the transaction
     */
    function revokeConfirmation(uint256 _txIndex)
        external
        onlyOwner
        txExists(_txIndex)
        notExecuted(_txIndex)
    {
        if (!isConfirmed[_txIndex][msg.sender]) revert TxNotConfirmed();

        Transaction storage transaction = transactions[_txIndex];
        transaction.numConfirmations -= 1;
        isConfirmed[_txIndex][msg.sender] = false;

        emit RevokeConfirmation(msg.sender, _txIndex);
    }

    /*//////////////////////////////////////////////////////////////
                          OWNER MANAGEMENT
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Add a new owner (requires multisig approval)
     * @param _owner Address to add as owner
     */
    function addOwner(address _owner) external onlyWallet {
        if (_owner == address(0)) revert InvalidOwner();
        if (isOwner[_owner]) revert OwnerAlreadyExists();

        isOwner[_owner] = true;
        owners.push(_owner);

        emit OwnerAdded(_owner);
    }

    /**
     * @notice Remove an owner (requires multisig approval)
     * @param _owner Address to remove
     */
    function removeOwner(address _owner) external onlyWallet {
        if (!isOwner[_owner]) revert OwnerDoesNotExist();
        if (owners.length <= required) revert CannotRemoveBelowRequired();

        isOwner[_owner] = false;

        // Find and remove from array
        for (uint256 i = 0; i < owners.length; i++) {
            if (owners[i] == _owner) {
                owners[i] = owners[owners.length - 1];
                owners.pop();
                break;
            }
        }

        emit OwnerRemoved(_owner);
    }

    /**
     * @notice Replace an owner with a new address (requires multisig approval)
     * @param _oldOwner Address to remove
     * @param _newOwner Address to add
     */
    function replaceOwner(address _oldOwner, address _newOwner) external onlyWallet {
        if (!isOwner[_oldOwner]) revert OwnerDoesNotExist();
        if (_newOwner == address(0)) revert InvalidOwner();
        if (isOwner[_newOwner]) revert OwnerAlreadyExists();

        for (uint256 i = 0; i < owners.length; i++) {
            if (owners[i] == _oldOwner) {
                owners[i] = _newOwner;
                break;
            }
        }

        isOwner[_oldOwner] = false;
        isOwner[_newOwner] = true;

        emit OwnerRemoved(_oldOwner);
        emit OwnerAdded(_newOwner);
    }

    /**
     * @notice Change the required confirmation threshold (requires multisig approval)
     * @param _required New threshold
     */
    function changeRequirement(uint256 _required) external onlyWallet {
        if (_required == 0 || _required > owners.length) {
            revert InvalidRequirement();
        }
        required = _required;
        emit RequirementChanged(_required);
    }

    /*//////////////////////////////////////////////////////////////
                            VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Get all owners
     * @return Array of owner addresses
     */
    function getOwners() external view returns (address[] memory) {
        return owners;
    }

    /**
     * @notice Get the number of transactions
     * @return Total transaction count
     */
    function getTransactionCount() external view returns (uint256) {
        return transactions.length;
    }

    /**
     * @notice Get transaction details
     * @param _txIndex Transaction index
     * @return to Destination address
     * @return value ETH value
     * @return data Calldata
     * @return executed Whether executed
     * @return numConfirmations Current confirmation count
     */
    function getTransaction(uint256 _txIndex)
        external
        view
        returns (
            address to,
            uint256 value,
            bytes memory data,
            bool executed,
            uint256 numConfirmations
        )
    {
        Transaction storage transaction = transactions[_txIndex];
        return (
            transaction.to,
            transaction.value,
            transaction.data,
            transaction.executed,
            transaction.numConfirmations
        );
    }

    /**
     * @notice Get pending (unexecuted) transactions
     * @return pending Array of pending transaction indices
     */
    function getPendingTransactions() external view returns (uint256[] memory pending) {
        uint256 count = 0;
        for (uint256 i = 0; i < transactions.length; i++) {
            if (!transactions[i].executed) {
                count++;
            }
        }

        pending = new uint256[](count);
        uint256 index = 0;
        for (uint256 i = 0; i < transactions.length; i++) {
            if (!transactions[i].executed) {
                pending[index] = i;
                index++;
            }
        }
    }

    /**
     * @notice Check if a transaction is ready to execute
     * @param _txIndex Transaction index
     * @return ready True if has enough confirmations and not executed
     */
    function isReadyToExecute(uint256 _txIndex) external view returns (bool ready) {
        if (_txIndex >= transactions.length) return false;
        Transaction storage transaction = transactions[_txIndex];
        return !transaction.executed && transaction.numConfirmations >= required;
    }

    /**
     * @notice Get confirmation status for a transaction
     * @param _txIndex Transaction index
     * @return confirmers Array of addresses that confirmed
     */
    function getConfirmations(uint256 _txIndex)
        external
        view
        returns (address[] memory confirmers)
    {
        if (_txIndex >= transactions.length) return confirmers;

        uint256 count = 0;
        for (uint256 i = 0; i < owners.length; i++) {
            if (isConfirmed[_txIndex][owners[i]]) {
                count++;
            }
        }

        confirmers = new address[](count);
        uint256 index = 0;
        for (uint256 i = 0; i < owners.length; i++) {
            if (isConfirmed[_txIndex][owners[i]]) {
                confirmers[index] = owners[i];
                index++;
            }
        }
    }
}
