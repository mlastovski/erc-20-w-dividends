// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

contract Token is ERC20, ReentrancyGuard {
    error ZeroAmount();
    error ZeroSupply();
    error NoTokensToBurn();
    error InsufficientReserve();
    error NoDividendsAvailable();
    error EthTransferFailed();
    error DirectTransferNotAllowed();
    error InvalidHolderIndex();

    uint256 private constant PRECISION = 1e36;
    uint256 public mintReserve;
    uint256 public dividendPerToken;

    mapping(address account => uint256 lastDividendPerToken) public dividendPerTokenPaid;
    mapping(address account => uint256 amount) public accumulatedDividends;
    mapping(address account => uint256 index) private _holderIndex;
    address[] private _holders;

    

    event TokensMinted(address indexed user, uint256 ethAmount, uint256 tokenAmount);
    event TokensBurned(address indexed user, address indexed recipient, uint256 tokenAmount, uint256 ethAmount);
    event DividendRecorded(address indexed sender, uint256 amount, uint256 newDividendPerToken);
    event DividendWithdrawn(address indexed user, address indexed recipient, uint256 amount);
    
    constructor() ERC20("Test token", "TEST") {}
    function mint() external payable nonReentrant {
        if (msg.value == 0) revert ZeroAmount();

        mintReserve += msg.value;
        _mint(msg.sender, msg.value);

        emit TokensMinted(msg.sender, msg.value, msg.value);
    }

    function burn(address recipient) external nonReentrant {
        uint256 amount = balanceOf(msg.sender);
        if (amount == 0) revert NoTokensToBurn();
        if (amount > mintReserve) revert InsufficientReserve();

        mintReserve -= amount;
        _burn(msg.sender, amount);
        _safeTransferETH(recipient, amount);

        emit TokensBurned(msg.sender, recipient, amount, amount);
    }

    function recordDividend() external payable {
        if (msg.value == 0) revert ZeroAmount();
        uint256 supply = totalSupply();

        if (supply == 0) revert ZeroSupply();
        uint256 dividendIncrease = (msg.value * PRECISION) / supply;

        // update counter
        dividendPerToken += dividendIncrease;

        emit DividendRecorded(msg.sender, msg.value, dividendPerToken);
    }

    function withdrawDividend(address recipient) external nonReentrant {
        _updateDividend(msg.sender);

        uint256 amount = accumulatedDividends[msg.sender];
        if (amount == 0) revert NoDividendsAvailable();
        accumulatedDividends[msg.sender] = 0;

        _safeTransferETH(recipient, amount);

        emit DividendWithdrawn(msg.sender, recipient, amount);
    }

    function getWithdrawableDividend(address account) public view returns (uint256 amount) {
        uint256 owedPerToken = dividendPerToken - dividendPerTokenPaid[account];
        uint256 newDividends = (balanceOf(account) * owedPerToken) / PRECISION;
        amount = accumulatedDividends[account] + newDividends;
    }

    function dividendPool() external view returns (uint256 amount) {
        amount = address(this).balance - mintReserve;
    }

    function getNumTokenHolders() external view returns (uint256 count) {
        count = _holders.length;
    }

    function getTokenHolder(uint256 index) external view returns (address holder) {
        if (index == 0 || index > _holders.length) revert InvalidHolderIndex();
        holder = _holders[index - 1];
    }

    function _updateDividend(address account) internal {
        if (account == address(0)) return;

        // Calculate and store owed dividends
        uint256 owedPerToken = dividendPerToken - dividendPerTokenPaid[account];
        if (owedPerToken > 0) {
            uint256 newDividends = (balanceOf(account) * owedPerToken) / PRECISION;
            accumulatedDividends[account] += newDividends;
        }

        // update snapshot 
        dividendPerTokenPaid[account] = dividendPerToken;
    }

    function _addHolder(address account) internal {
        if (_holderIndex[account] == 0) {
            _holders.push(account);
            _holderIndex[account] = _holders.length; 
        }
    }

    function _removeHolder(address account) internal {
        uint256 index = _holderIndex[account];
        if (index == 0) return; // not a holder

        uint256 lastIndex = _holders.length;
        if (index != lastIndex) {
            // move last element to the removed position
            address lastHolder = _holders[lastIndex - 1];
            _holders[index - 1] = lastHolder;
            _holderIndex[lastHolder] = index;
        }

        _holders.pop();
        _holderIndex[account] = 0;
    }

    function _update(address from, address to, uint256 value) internal override {
        _updateDividend(from);
        _updateDividend(to);

        uint256 fromBalanceBefore = from != address(0) ? balanceOf(from) : 0;
        uint256 toBalanceBefore = to != address(0) ? balanceOf(to) : 0;

        super._update(from, to, value);

        if (to != address(0) && toBalanceBefore == 0 && balanceOf(to) > 0) {
            _addHolder(to);
        }

        if (from != address(0) && fromBalanceBefore > 0 && balanceOf(from) == 0) {
            _removeHolder(from);
        }
    }

    function _safeTransferETH(address to, uint256 amount) internal {
        (bool success,) = payable(to).call{value: amount}("");
        if (!success) revert EthTransferFailed();
    }

    // revert direct ETH transfers to preserve math calculations integrity
    receive() external payable {
        revert DirectTransferNotAllowed();
    }
}
