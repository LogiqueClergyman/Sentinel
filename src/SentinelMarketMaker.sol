// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IERC20} from "openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import {IPoolManager, SwapParams} from "@uniswap/v4-core/src/interfaces/IPoolManager.sol";
import {PoolKey} from "@uniswap/v4-core/src/types/PoolKey.sol";
import {Currency} from "@uniswap/v4-core/src/types/Currency.sol";
import {IHooks} from "@uniswap/v4-core/src/interfaces/IHooks.sol";
import {BalanceDelta} from "@uniswap/v4-core/src/types/BalanceDelta.sol";
import {Ownable} from "openzeppelin-contracts/contracts/access/Ownable.sol";
import {AbstractCallback} from "reactive-lib/abstract-base/AbstractCallback.sol";

interface IDemoRouter {
    function swap(
        PoolKey calldata key,
        SwapParams calldata params,
        bytes calldata hookData
    ) external returns (BalanceDelta);
}

contract SentinelMarketMaker is AbstractCallback, Ownable {
    address public immutable USDC_TOKEN;
    address public immutable WETH_TOKEN;
    address public immutable ROUTER;
    address public immutable HOOK;

    bytes32 public constant CLEARANCE_FLAG = keccak256("SENTINEL_CLEARANCE_V1");

    address public clearingHouse;

    constructor(
        address _usdcToken,
        address _wethToken,
        address _router,
        address _hook,
        address _callbackSender,
        address _owner
    ) AbstractCallback(_callbackSender) Ownable(_owner) {
        USDC_TOKEN = _usdcToken;
        WETH_TOKEN = _wethToken;
        ROUTER = _router;
        HOOK = _hook;
    }

    function setClearingHouse(address _clearingHouse) external onlyOwner {
        clearingHouse = _clearingHouse;
    }

    /// @notice Execute the clearance swap. Restricted to only allow calls from the Callback Proxy.
    /// @param reactiveContract The address of the calling reactive contract (passed via first argument of payload by RVM).
    /// @param tokenIn The token that was deposited/owed.
    /// @param cumulativeDebt The total debt to net.
    function executeClearance(
        address reactiveContract,
        address tokenIn,
        int256 cumulativeDebt
    ) external authorizedSenderOnly {
        require(clearingHouse == address(0) || reactiveContract == clearingHouse, "Unauthorized clearing house");

        bool isUsdc = tokenIn == USDC_TOKEN;
        bool zeroForOne = !isUsdc; // true if USDC -> WETH (buying WETH to clear WETH debt)

        address inputTokenAddress = zeroForOne ? USDC_TOKEN : WETH_TOKEN;
        uint256 absDebt = cumulativeDebt < 0 ? uint256(-cumulativeDebt) : uint256(cumulativeDebt);

        if (absDebt == 0) return;

        // 1. Approve router for the input token
        IERC20(inputTokenAddress).approve(ROUTER, type(uint256).max);

        // 2. Build swap params
        int256 amountSpecified;
        if (zeroForOne) {
            amountSpecified = int256(absDebt + 1_000_000_000_000); // add some dust to ensure absIncoming > absStanding
        } else {
            amountSpecified = -1_000_000_000_000_000_000; // 1 WETH
        }

        uint160 sqrtPriceLimitX96 = zeroForOne
            ? 4295128740 // MIN_SQRT_PRICE + 1
            : 1461446703485210103287273052203988822378723970341; // MAX_SQRT_PRICE - 1

        PoolKey memory poolKey = PoolKey({
            currency0: Currency.wrap(USDC_TOKEN < WETH_TOKEN ? USDC_TOKEN : WETH_TOKEN),
            currency1: Currency.wrap(USDC_TOKEN < WETH_TOKEN ? WETH_TOKEN : USDC_TOKEN),
            fee: 8388608,
            tickSpacing: 60,
            hooks: IHooks(HOOK)
        });

        bytes memory hookData = abi.encode(CLEARANCE_FLAG, address(this));

        // Execute swap through DemoRouter
        IDemoRouter(ROUTER).swap(
            poolKey,
            SwapParams({
                zeroForOne: zeroForOne,
                amountSpecified: amountSpecified,
                sqrtPriceLimitX96: sqrtPriceLimitX96
            }),
            hookData
        );
    }

    function authorizeSender(address sender) external onlyOwner {
        addAuthorizedSender(sender);
    }

    function deauthorizeSender(address sender) external onlyOwner {
        removeAuthorizedSender(sender);
    }
}
