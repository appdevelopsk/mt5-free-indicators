# Free MT5 Indicators, Scripts and Test EAs

Small, open-source tools for MetaTrader 5 (MQL5). No DLLs, no licence checks, no web requests. Indicators only draw on the chart; scripts only read your account history; the test EAs are research code for the Strategy Tester.

## Indicators

| Indicator | What it shows |
|---|---|
| [Currency Strength Meter](src/FXEA_Currency_Strength.mq5) | Ranks the 8 major currencies by relative strength |
| [Trading Session Highlighter](src/FXEA_Session_Highlighter.mq5) | Tokyo, London and New York sessions as coloured boxes |
| [Spread and Cost Monitor](src/FXEA_Spread_Monitor.mq5) | Live spread, average spread and the cost of a 1-lot trade |
| [Volatility Squeeze](src/FXEA_Volatility_Squeeze.mq5) | Bollinger Bands inside Keltner Channels (squeeze) and the release |

## Trade history scripts

Run on any account (demo or live). They read the deal history, print a summary and save a CSV to `MQL5/Files`.

| Script | What it reports | MQL5 Code Base |
|---|---|---|
| [Trade History Seasonality](scripts/TradeHistorySeasonality.mq5) | Profit and win rate by calendar month and weekday | [80789](https://www.mql5.com/en/code/80789) |
| [Yearly Win Rate vs Return](scripts/YearlyWinRateVsReturn.mq5) | Win rate and return per year, with the January result | [80793](https://www.mql5.com/en/code/80793) |
| [Losing Streak Report](scripts/LosingStreakReport.mq5) | Longest losing streak vs the streak expected from your win rate | [80796](https://www.mql5.com/en/code/80796) |
| [Entry Hour and Holding Time](scripts/EntryHourHoldingTimeReport.mq5) | Results by entry hour and by holding time | [80798](https://www.mql5.com/en/code/80798) |

![Losing Streak Report](img/losing_streak.png)

## Test EAs (Strategy Tester research)

Each EA has a control mode so you can compare the rule on and off with the same entries.

| EA | What it tests | MQL5 Code Base |
|---|---|---|
| [Squeeze Release Test](experts/SqueezeReleaseTest.mq5) | Entering on a volatility squeeze release vs a control entry | [80726](https://www.mql5.com/en/code/80726) |
| [Daily Loss Cap Test](experts/DailyLossCapTest.mq5) | Session range breakout with and without a daily realized loss cap | [80729](https://www.mql5.com/en/code/80729) |
| [Break-Even Test](experts/BreakEvenTest.mq5) | EMA cross with different break-even triggers, with a trade journal | [80731](https://www.mql5.com/en/code/80731) |

These are research tools, not trading systems. Past test results do not guarantee future results.

## Currency Strength Meter

![Currency Strength Meter](img/currency_strength.png)

Strength is the average rate of change of each currency against the other seven over the last `InpLookback` bars of `InpTimeframe`. The panel compares the latest price with the close `InpLookback` bars ago, so the ranking updates as the current bar moves.

If your broker adds a suffix to symbol names (for example `EURUSDm` or `EURUSD.raw`), put it in `InpSuffix`.

## Trading Session Highlighter

![Trading Session Highlighter](img/session_highlighter.png)

Each session has its own on/off switch, start hour, end hour and colour. Hours are in broker server time, so adjust them to your broker's GMT offset. `InpDaysBack` limits how many days are drawn.

## Spread and Cost Monitor

![Spread and Cost Monitor](img/spread_monitor.png)

Shows the current spread, the average spread since the indicator was attached, and the spread cost of a 1-lot trade in account currency. The status line changes colour when the spread exceeds `InpWarnSpread` points.

## Volatility Squeeze

![Volatility Squeeze](img/volatility_squeeze.png)

## Install

1. In MetaTrader 5, open **File > Open Data Folder**.
2. Copy `src/*.mq5` into `MQL5/Indicators`, `scripts/*.mq5` into `MQL5/Scripts` and `experts/*.mq5` into `MQL5/Experts`.
3. Compile them in MetaEditor (F7), or restart the terminal.
4. Drag the indicator from the Navigator onto a chart.

## More

More free indicators and EA backtest reports: [fxea365.com/en/indicators](https://fxea365.com/en/indicators)

中文: 免费 MT5 指标与 EA 回测报告 → [fxea365.com/zh-CN/indicators](https://fxea365.com/zh-CN/indicators)

## License

[MIT](LICENSE)
