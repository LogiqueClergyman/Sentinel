// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IPoolManager, SwapParams, ModifyLiquidityParams} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {IUnlockCallback} from "@uniswap/v4-core/src/interfaces/callback/IUnlockCallback.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract DemoRouter is IUnlockCallback {
    IPoolManager public immutable poolManager;

    enum ActionType { SWAP, ADD_LIQUIDITY }

    struct CallbackData {
        ActionType action;
        address sender;
        PoolKey key;
        bytes actionParams;
    }

    struct InternalSwapParams {
        SwapParams params;
        bytes hookData;
    }

    struct InternalLiquidityParams {
        ModifyLiquidityParams params;
        bytes hookData;
    }

    constructor(IPoolManager _poolManager) {
        poolManager = _poolManager;
    }

    // ── Swaps ─────────────────────────────────────────────────────────────────

    function swap(
        PoolKey calldata key,
        SwapParams calldata params,
        bytes calldata hookData
    ) external returns (BalanceDelta delta) {
        bytes memory data = abi.encode(CallbackData({
            action: ActionType.SWAP,
            sender: msg.sender,
            key: key,
            actionParams: abi.encode(InternalSwapParams({ params: params, hookData: hookData }))
        }));

        bytes memory result = poolManager.unlock(data);
        delta = abi.decode(result, (BalanceDelta));
    }

    // ── Liquidity ─────────────────────────────────────────────────────────────

    function addLiquidity(
        PoolKey calldata key,
        ModifyLiquidityParams calldata params,
        bytes calldata hookData
    ) external returns (BalanceDelta delta) {
        bytes memory data = abi.encode(CallbackData({
            action: ActionType.ADD_LIQUIDITY,
            sender: msg.sender,
            key: key,
            actionParams: abi.encode(InternalLiquidityParams({ params: params, hookData: hookData }))
        }));

        bytes memory result = poolManager.unlock(data);
        delta = abi.decode(result, (BalanceDelta));
    }

    // ── Helpers ───────────────────────────────────────────────────────────────

    function settleHelper(Currency currency, address payer, int256 amount) internal {
        if (amount < 0) {
            uint256 valueToSettle = uint256(-amount);
            poolManager.sync(currency);
            IERC20(Currency.unwrap(currency)).transferFrom(payer, address(this), valueToSettle);
            IERC20(Currency.unwrap(currency)).transfer(address(poolManager), valueToSettle);
            poolManager.settle();
        }
    }

    function takeHelper(Currency currency, address recipient, int256 amount) internal {
        if (amount > 0) {
            poolManager.take(currency, recipient, uint256(amount));
        }
    }

    // ── Unlock Callback ───────────────────────────────────────────────────────

    function unlockCallback(bytes calldata data) external returns (bytes memory) {
        require(msg.sender == address(poolManager), "Only PoolManager");
        CallbackData memory cb = abi.decode(data, (CallbackData));

        if (cb.action == ActionType.SWAP) {
            InternalSwapParams memory swapParams = abi.decode(cb.actionParams, (InternalSwapParams));
            BalanceDelta delta = poolManager.swap(cb.key, swapParams.params, swapParams.hookData);

            settleHelper(cb.key.currency0, cb.sender, delta.amount0());
            settleHelper(cb.key.currency1, cb.sender, delta.amount1());

            takeHelper(cb.key.currency0, cb.sender, delta.amount0());
            takeHelper(cb.key.currency1, cb.sender, delta.amount1());

            return abi.encode(delta);

        } else if (cb.action == ActionType.ADD_LIQUIDITY) {
            InternalLiquidityParams memory liqParams = abi.decode(cb.actionParams, (InternalLiquidityParams));
            (BalanceDelta delta, ) = poolManager.modifyLiquidity(cb.key, liqParams.params, liqParams.hookData);

            settleHelper(cb.key.currency0, cb.sender, delta.amount0());
            settleHelper(cb.key.currency1, cb.sender, delta.amount1());

            takeHelper(cb.key.currency0, cb.sender, delta.amount0());
            takeHelper(cb.key.currency1, cb.sender, delta.amount1());

            return abi.encode(delta);
        }

        revert("Unknown action");
    }
}
