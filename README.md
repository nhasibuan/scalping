# ScalpingEA

[![MQL4](https://img.shields.io/badge/MQL4-MetaTrader4-blue)](https://www.metatrader4.com/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Status](https://img.shields.io/badge/status-development-orange)]()

> **ScalpingEA** is a MetaTrader 4 Expert Advisor (EA) designed for scalping on M1/M5 timeframes.  
> It combines ADX trend strength, ATR-based volatility, Stochastic %K momentum, Martingale recovery, Breakeven, and Trailing Stop — with a fixed **$1 money-based Take Profit** target.

---

## Table of Contents

- [Strategy Overview](#strategy-overview)
- [Features](#features)
- [Input Parameters](#input-parameters)
- [Data Dictionary](#data-dictionary)
- [Data Flow Diagram](#data-flow-diagram)
- [Entry Logic](#entry-logic)
- [Exit Logic](#exit-logic)
- [Martingale Logic](#martingale-logic)
- [Installation](#installation)
- [Backtesting](#backtesting)
- [Risk Warning](#risk-warning)
- [File Structure](#file-structure)

---

## Strategy Overview

ScalpingEA trades on short timeframes (M1 or M5) using a confluence of three indicators:

| Indicator | Role |
|-----------|------|
| **ADX** | Measures trend strength — only trade when ADX > threshold |
| **ATR** | Measures volatility — sets SL distance and candle speed filter |
| **Stochastic %K** | Momentum timing — entry only when %K is at extremes |

After entry, the EA manages trades via:
- **Breakeven** — moves SL to open price once a profit threshold is reached
- **Trailing Stop** — follows price to lock in profits
- **TP $1** — closes trade when floating profit ≥ $1 USD (money-based)
- **Martingale** — doubles lot after a loss (up to a configurable max level)

---

## Features

- ✅ Single `.mq4` file, clean modular code
- ✅ ADX + DI directional filter
- ✅ ATR-based Stop Loss
- ✅ Stochastic %K entry timing
- ✅ Candle body speed filter (vs ATR)
- ✅ $1 money-based Take Profit (pair & lot adaptive)
- ✅ Breakeven on configurable pip profit
- ✅ Trailing stop with configurable step
- ✅ Martingale with max level cap and auto-reset
- ✅ MagicNumber isolation — manages only its own orders
- ✅ NormalizeLot — broker-safe lot sizing

---

## Input Parameters

### General
| Parameter | Default | Description |
|-----------|---------|-------------|
| `MagicNumber` | 12345 | Unique ID to identify EA's orders |
| `Slippage` | 3 | Max slippage in points |
| `TF` | PERIOD_M5 | Trading timeframe (M1 or M5) |

### ADX
| Parameter | Default | Description |
|-----------|---------|-------------|
| `ADX_Period` | 14 | ADX calculation period |
| `ADX_MinStrength` | 20.0 | Minimum ADX value to allow entry |

### ATR
| Parameter | Default | Description |
|-----------|---------|-------------|
| `ATR_Period` | 14 | ATR calculation period |
| `SL_ATR_Mult` | 1.5 | Stop Loss = ATR × this multiplier |

### Stochastic
| Parameter | Default | Description |
|-----------|---------|-------------|
| `Stoch_K` | 5 | %K period |
| `Stoch_D` | 3 | %D smoothing |
| `Stoch_Slowing` | 3 | Slowing period |
| `Stoch_Overbought` | 80.0 | %K level considered overbought (SELL zone) |
| `Stoch_Oversold` | 20.0 | %K level considered oversold (BUY zone) |

### Money Management
| Parameter | Default | Description |
|-----------|---------|-------------|
| `BaseLot` | 0.01 | Starting lot size |
| `MaxLot` | 1.00 | Maximum allowed lot |
| `TP_Dollar` | 1.00 | Take Profit target in USD |

### Martingale
| Parameter | Default | Description |
|-----------|---------|-------------|
| `UseMartingale` | true | Enable/disable martingale |
| `MartingaleMultip` | 2.0 | Lot multiplier after loss |
| `MaxMartingaleLevel` | 4 | Max consecutive martingale steps before reset |

### Breakeven
| Parameter | Default | Description |
|-----------|---------|-------------|
| `UseBreakeven` | true | Enable/disable breakeven |
| `BE_ProfitPips` | 5.0 | Pips in profit before SL moves to entry price |

### Trailing Stop
| Parameter | Default | Description |
|-----------|---------|-------------|
| `UseTrailing` | true | Enable/disable trailing stop |
| `TrailingPips` | 8.0 | Distance behind price for trailing SL |
| `TrailingStep` | 2.0 | Minimum step to move SL (prevents over-modification) |

---

## Data Dictionary

### Global State Variables

| Variable | Type | Description |
|----------|------|-------------|
| `g_martingaleLevel` | int | Current martingale step count (0 = base) |
| `g_lastOrderType` | int | Last order type: OP_BUY (0) or OP_SELL (1) |
| `g_currentLot` | double | Current lot size (adjusted by martingale) |
| `g_pip` | double | Pip size: 0.0001 for 4/5-digit, 0.01 for JPY pairs |

### Indicator Values (runtime, per tick)

| Variable | Source | Description |
|----------|--------|-------------|
| `adx` | `iADX()` | ADX main line value |
| `plusDI` | `iADX()` | +DI directional indicator |
| `minusDI` | `iADX()` | -DI directional indicator |
| `atr` | `iATR()` | Average True Range |
| `stochK` | `iStochastic()` | Stochastic %K value |

### Order Fields

| Field | Source | Description |
|-------|--------|-------------|
| `price` | Ask/Bid | Entry price |
| `sl` | `CalculateSL()` | Stop Loss = entry ± ATR × SL_ATR_Mult |
| `tp` | `CalculateTPByMoney()` | Take Profit price (derived from $1 target) |
| `lot` | `NormalizeLot()` | Final normalized lot size |

### TP Money Formula

```
tpPips    = TP_Dollar / (lot × pipValue)
pipValue  = TickValue × (pip / Point)
tpDist    = tpPips × pip
```

---

## Data Flow Diagram

```
┌─────────────────────────────────────────────┐
│                  OnTick()                   │
│   Triggered every new price tick            │
└─────────────────┬───────────────────────────┘
                  │
          ┌───────▼────────┐
          │  IsNewBar()?   │──── NO ──► SKIP
          └───────┬────────┘
                 YES
                  │
     ┌────────────▼────────────┐
     │   ManageOpenTrades()    │
     │  ┌─────────────────┐   │
     │  │ ApplyBreakeven() │   │
     │  │ ApplyTrailing()  │   │
     │  │ CheckTPByMoney() │   │
     │  └─────────────────┘   │
     └────────────┬────────────┘
                  │
          ┌───────▼────────┐
          │CountOrders()>0?│──── YES ──► SKIP
          └───────┬────────┘
                 NO
                  │
     ┌────────────▼────────────┐
     │    GetTradeSignal()     │
     │  ADX > MinStrength?     │──── NO ──► NO TRADE
     │  +DI vs -DI direction?  │
     │  %K at extreme zone?    │
     │  IsCandleFast()?        │
     └────────────┬────────────┘
                  │
         ┌────────▼─────────┐
         │  Signal = BUY /  │
         │  SELL / NONE     │
         └────────┬─────────┘
                  │
     ┌────────────▼────────────┐
     │       OpenOrder()       │
     │  CalculateSL() (ATR)    │
     │  CalculateTPByMoney()   │
     │  NormalizeLot()         │
     │  OrderSend()            │
     └────────────┬────────────┘
                  │
     ┌────────────▼────────────┐
     │   Trade Closed Event    │
     │   OnTradeClosed(win?)   │
     │  WIN  → Reset lot       │
     │  LOSS → Martingale ×    │
     │  MAX  → Force reset     │
     └─────────────────────────┘
```

---

## Entry Logic

### BUY Signal
- ADX > `ADX_MinStrength` (trend is strong)
- `+DI > -DI` (uptrend direction)
- `%K < Stoch_Oversold` (oversold, momentum turning up)
- Candle body ≥ 50% of ATR (price moving fast enough)

### SELL Signal
- ADX > `ADX_MinStrength` (trend is strong)
- `-DI > +DI` (downtrend direction)
- `%K > Stoch_Overbought` (overbought, momentum turning down)
- Candle body ≥ 50% of ATR (price moving fast enough)

---

## Exit Logic

| Method | Trigger | Action |
|--------|---------|--------|
| **TP price** | Price hits TP level | Auto-closed by MT4 |
| **CheckTPByMoney()** | `OrderProfit() >= $1` | Manual close by EA |
| **Breakeven** | Profit ≥ `BE_ProfitPips` | SL moved to open price + 1 pip |
| **Trailing Stop** | Price moves `TrailingPips` away | SL follows price |
| **Stop Loss** | Price hits SL | Auto-closed by MT4 → triggers Martingale |

---

## Martingale Logic

```
After WIN  → lot = BaseLot,  martingaleLevel = 0
After LOSS → lot = lot × MartingaleMultip,  martingaleLevel++
If level > MaxMartingaleLevel → force reset to BaseLot
```

> ⚠️ Martingale amplifies risk exponentially. With `BaseLot=0.01` and `MartingaleMultip=2`,  
> 4 consecutive losses = 0.01 → 0.02 → 0.04 → 0.08 → 0.16 lot.

---

## Installation

1. Copy `ScalpingEA.mq4` to:
   ```
   MT4_Data_Folder/MQL4/Experts/
   ```
2. Open MetaEditor → Compile (F7)
3. Drag EA onto M1 or M5 chart
4. Enable **AutoTrading** in MT4 toolbar
5. Adjust input parameters as needed

---

## Backtesting

1. Open **Strategy Tester** in MT4 (Ctrl+R)
2. Select `ScalpingEA` as Expert Advisor
3. Set model: **Every tick**
4. Set spread: use **current** or broker-realistic value
5. Date range: minimum 3 months recommended
6. Optimize parameters starting with `ADX_MinStrength`, `BE_ProfitPips`, `TrailingPips`

---

## Risk Warning

> ⚠️ **Martingale strategies carry significant risk of large drawdown.**  
> This EA is provided for educational and development purposes.  
> Always test thoroughly on a **demo account** before live trading.  
> Past performance does not guarantee future results.

---

## File Structure

```
scalping/
├── ScalpingEA.mq4     # Main Expert Advisor source code
└── README.md          # This documentation
```

---

*Generated by ScalpingEA documentation system | Author: Delima | 2026*
