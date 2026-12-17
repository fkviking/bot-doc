---
title: 10. Formulas in C++
section: 10
summary: 'C++ formulas: access to market and portfolio data, changing parameters, plus the limits and the debugging workflow.'
---

# Formulas in C++ <Anchor :ids="['cpp']" />

In addition to the standard portfolio settings, there is an optional category of portfolio and instrument settings that allows writing short code fragments in C++. Such fragments are referred to as formulas.  

Wherever there is a choice between using a constant or a formula as a value, the default is a constant (for example, the `ratio` parameter can be specified as a constant [Ratio](params-description.md#s.ratio) or as formulas [Ratio buy formula](params-description.md#s.ratio_b_formula) and [Ratio sell formula](params-description.md#s.ratio_s_formula)).  

Formulas provide a powerful mechanism that significantly increases the variety of strategies that can be implemented with the robot. However, using this mechanism requires certain programming skills. It is recommended to first test portfolios that use formulas in virtual trading mode.  

The following sections describe formula capabilities, how to write and debug them, the restrictions applied to formula code, and general recommendations.


## Formula Editor

Formulas in C++ can be edited in the `Formulas` tab of the portfolio settings window, opened by clicking the <img src="@images/icons/settings_black.svg" width="16" height="16"/> icon.

Formulas can be written either for the portfolio or for individual instruments.

- For the portfolio: [Trade formula](params-description.md#p.trade_formula), [Extra field#1](params-description.md#p.ext_field1_), [Extra field#2](params-description.md#p.ext_field2_).
- For instruments: [Count formula](params-description.md#s.count_formula), [Ratio buy formula](params-description.md#s.ratio_b_formula), [Ratio sell formula](params-description.md#s.ratio_s_formula).

The editor provides a test execution option for the selected formula (`Test` button). In this case, the `-DDEBUG` flag is added at compilation, and a temporary copy of the portfolio is created at formula evaluation. **However, if the formula modifies portfolio fields and a portfolio with the same name exists, changes will apply to that portfolio.**

When `Test` is pressed:
1. The formula is compiled.
2. It is executed on current market data and current portfolio parameters.

Successful compilation and execution on one dataset does **not** guarantee correct execution on other datasets. It is the user’s responsibility to ensure proper formula behavior across all possible portfolio parameters and market data. Common errors in formulas that may cause the robot to crash are described [here](#errors).

Both enabled and disabled formulas can be edited.
 

## Basic Principles of Writing Formulas

- Formulas are written in C++ (C++17 standard). C++ is an unsafe language — incorrect code can cause the robot to crash. You are fully responsible for ensuring the correctness of your code.
- You only write the body of the corresponding functions. Every function must return a value of type `double`.
- Including additional header files, even from the standard library, is not allowed.
- Any operations involving the file system or networking (e.g., opening sockets) are strictly prohibited. If you need to obtain external data, use the [WebSocket API](api.md#api).
- The main trading algorithm is single-threaded. Formulas are executed in the same thread, and their execution blocks the rest of the algorithm. Formulas must not contain long-running operations. They must also not rely on loops waiting for changes in parameters (either from the user or from the algorithm), as no portfolio parameter calculations or updates occur during formula execution.
- The maximum length for each formula field in a portfolio is `12000` bytes (this value can be checked in the [portfolio template](api.html#get_template_id)).  
  This size is a balance between overall platform performance and enough room for typical user code.  
  If you hit the limit:
  - Remove comments (especially those containing non-ASCII characters).
  - Shorten variable names.  
  If space is still insufficient, keep in mind that formulas are intended for small algorithm extensions. For more advanced customization, use the [WebSocket API](api.html#api).
- All strings in formula code must be valid `UTF-8`. All length limits for string fields (portfolios, instruments, etc.) are defined in this documentation and in templates. Limits are specified in bytes.
- In the robot, quantities in orders, trades, and positions are always integers. This design avoids issues with floating-point operations. In the C++ API, quantities and positions are also integers for the same reason.  
  To convert between integers and the fractional values shown on exchange websites (for exchanges that allow fractional quantities), the affected objects include a `lot_size` field:  
  - To convert from integer to fractional: `value * lot_size`  
  - To convert from fractional to integer: `value / lot_size`  
  Portfolio and instrument parameters that use `lot_size` are explicitly marked in their descriptions.
- Exception handling is recommended when writing formulas. If a method described below may throw an exception, its description specifies which exception. Other functions, such as string-related operations, may also throw exceptions. Exception handling allows you to control code behavior in edge cases, reduces logged errors, and lowers the risk of non-ignorable error messages.
- You can access any portfolio, any instrument in a portfolio, and any exchange instrument that is included in at least one of your portfolios.
- You can modify certain portfolio and instrument fields. Changing these values may disrupt the built-in algorithm. To handle emergencies, the portfolio actions menu includes an option to stop all trading and disable all formula calculations: [Stop formulas](getting-started.md#portfolio_actions.stop_formulas).
- A portfolio (`portfolio` structure) includes the `data()` method, which provides access to a dictionary for storing values between formula calls. **These values are not available in the API and are not persisted when the robot is stopped.**
- A portfolio (`portfolio` structure) includes the methods `uf0(), ..., uf19()` and `set_uf0(), ..., set_uf19()`. These provide access to user fields not used by the built-in algorithm. They are intended for user-defined logic. Values of these fields are available through the API and behave like regular portfolio fields but are reserved for user use.


**Important!** If a field value for a financial instrument has not yet been received from the exchange, or if the exchange does not provide this value for the instrument, the result will be `0`.  
For example, on an empty order book you may receive `0` as the bid or ask price. Always check values against zero in situations where it is critical (e.g., division, or calculating the midpoint between bid and ask).  
To distinguish between a true zero bid/ask and a missing price, check the bid/ask volume.

**Important!** Do not rely on undocumented behavior of the platform. Any undocumented functionality may change without notice.

**Important!** If formulas modify portfolio parameters that are also modified by the algorithm, this may lead to unexpected behavior.


## Recommendations for Filtering Market Data <Anchor :ids="['md-filter']" />

- When using best bid/ask prices of instruments, always verify that [these prices actually exist](#bid-offer-check) (i.e., both price and volume must be non-zero).
- When using order books, verify that [the order book is available for the instrument](#order-book-check). It is also recommended to check each side of the order book for emptiness.
- When using best bid/ask prices and/or order books, verify that the best bid price is strictly lower than the best ask price.  
  (On some exchanges, it is possible for the best bid to be greater than or equal to the best ask. However, in such cases it is unclear how trading logic should behave, and you may end up selling cheaper than you are buying.)
- To ensure market data is up-to-date, verify that the [market data connection is in the `online` state](#market-data-check).
- In some cases, verify that [the instrument is currently tradable on the exchange](#trading-status-check).


## Basic Principles of Formula Debugging <Anchor :ids="['cpp-debug']" />

- Debugging is expected to be done using `debug output`.
- Any user-defined output should be written to the log using the [appropriate functions](#cpp-debug-functions).
- Since all data between the robot and the web interface is transmitted over the network, it is recommended to send messages that are "not too large" and "not too frequent."  
  Large volumes of log data generate many messages, which are delivered to the web interface in batches. As a result, log messages may appear significantly later than the actual event.
- To limit the frequency of log writes during debugging, use a [timer](#timers). (Before production use, remove both the timer and log output.)
- Because debugging user code usually depends on market data, it is recommended to test on low-liquidity instruments. With fewer data points, results are easier to analyze.

Example: logging the portfolio fields [Lim_sell](params-description.md#p.lim_s) and [Lim_buy](params-description.md#p.lim_b) once per second:

```C
static timers::timer t(1000000000LL);
if (t.tick())
{
    portfolio p = get_portfolio();
    std::stringstream s;
    s << std::fixed << p.name() << " Lim_sell=" << p.lim_s() << ", Lim_buy=" << p.lim_b();
    log_info(s.str());
}
```

## Accessing Market Data for Financial Instruments <Anchor :ids="['market-data-access']" />

| Function                                                | Description                                                                 |
|---------------------------------------------------------|-----------------------------------------------------------------------------|
| struct security get_security(const std::string& s)      | Returns the instrument by its [SecKey](params-description.md#s.sec_key) `s`. |
| struct security get_security(const char* s)             | Returns the instrument by its [SecKey](params-description.md#s.sec_key) `s`. |
| struct security get_security()                          | Returns the instrument corresponding to the main financial instrument of the current portfolio. |
| struct security get_security(const security_fields& sf) | Returns the instrument corresponding to the specified portfolio instrument. |

Methods of `security`:

| Method                           | Description                                                                 |
|----------------------------------|-----------------------------------------------------------------------------|
| double theor_price()             | Theoretical price (available only for options).                             |
| double bid()<Anchor hide :ids="['bid-offer-check']" />                    | Best bid price (`0` if unavailable; recommended to check together with `amount_bid`). |
| double offer()                   | Best ask price (`0` if unavailable; recommended to check together with `amount_offer`). |
| double mid_price()               | Midpoint of best bid and best ask. If one side is missing, returns the other. If both are missing, throws `std::range_error`. |
| double exp_date()                | Expiration date, in epoch format.                                           |
| double strike()                  | Strike price (available only for options).                                  |
| long long amount_offer()         | Ask volume in lots.                                                         |
| long long amount_bid()           | Bid volume in lots.                                                         |
| double limit_up()                | Upper price limit allowed by the exchange.                                  |
| double limit_down()              | Lower price limit allowed by the exchange.                                  |
| int trading_status()<Anchor hide :ids="['trading-status-check']" />            | Trading status of the instrument on the exchange (bitmask, possible flags: [TRADING_CAN_PLACE](#__trading_can_place__), [TRADING_CAN_CANCEL](#__trading_can_cancel__), [example](#__sec_status_check__)). |
| int conn_online()<Anchor hide :ids="['market-data-check']" />               | Market data connection status in the robot (bitmask, possible flags: [MARKET_DATA_BESTS_ONLINE](#__market_data_bests_online__), [MARKET_DATA_OB_ONLINE](#__market_data_ob_online__), [example](#__sec_status_check__)). |
| double min_step()                | Minimum price tick size.                                                    |
| double lot_round()<Anchor hide :ids="['lot-round']" />               | The rounding value for the quantity when placing an order (for example, for a financial instrument, the quantity step in an order is `10`; the order quantity when placing will be rounded to a multiple of `10`; this is `lot_round`) |
| double lot_qty()<Anchor hide :ids="['lot-qty']" />               | For the Moscow Exchange fond/derivatives/currency markets, this is the number of financial instruments in a standard lot; for other connections, returns `1` |
| double lot_size()                | Multiplier for converting fractional volumes to integers.                   |
| double funding_rate()            | Funding rate; available only for some crypto connections                                                          |
| long long funding_time()         | Time of the next funding, in epoch format; available only for some crypto connections                            |
| double round_price(double price, bool to_buy) const | round the price to the current price step |
| double next_price(double price) const | get the next (higher) price, rounded to the current price step |
| double prev_price(double price) const | get the previous (lower) price, rounded to the current price step |
| const spb_commons& spb_common()  | Structure with additional fields (described below).                         |
| order_book orderbook()           | Structure with methods (described below).                                   |

Fields of the `spb_commons` structure (values are non-zero only for instruments from `SPBEX`):

| Name                    | Type       | Description                                                       |
|-------------------------|------------|-------------------------------------------------------------------|
| price_last              | double     | Last trade price.                                                  |
| price_open              | double     | Opening trade price of the session.                               |
| price_close             | double     | Official closing price.                                           |
| price_high              | double     | Highest trade price.                                              |
| price_low               | double     | Lowest trade price.                                               |
| price_auction_close_prev| double     | Previous day’s auction close price.                               |
| price_halt              | double     | Price used to determine trading halts.                            |
| price_official_min_time | long long  | Time of the last update of the current minimum price.             |
| price_indicative        | double     | Indicative market price.                                          |
| price_close_prev        | double     | Official closing price of the previous day.                       |
| price_official          | double     | Official online price (current price).                            |
| price_vwap_day_prev     | double     | VWAP of the main session from the previous day.                   |
| price_vwap_day          | double     | VWAP of the main session of the current day.                      |
| price_current           | double     | Current quote.                                                    |
| price_average           | double     | Average weighted price.                                           |
| time_last               | long long  | Timestamp of the last trade.                                      |
| price_prev_period_close | double     | Last trade price of the previous day.                             |

[_Example:_](#__Example1__) Example of accessing fields of the `spb_commons` structure.

Methods of `order_book`:

| Method                 | Description                                                                                                                                                         |
|------------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| bool is_available()<Anchor hide :ids="['order-book-check']" /> | Checks whether the order book for the instrument is currently available.                                                                                  |
| bool has_next_bid()    | Returns whether there is another bid in the bid list.                                                                                                               |
| bool has_next_offer()  | Returns whether there is another ask in the ask list.                                                                                                           |
| std::pair next_bid()   | Returns the current bid as a pair: price + volume. If no bid is available, throws `std::out_of_range`. Advances the pointer to the next bid in the list.            |
| std::pair next_offer() | Returns the current ask as a pair: price + volume. If no ask is available, throws `std::out_of_range`. Advances the pointer to the next ask in the list.      |

Conceptually, `order_book` acts as an iterator over two lists: bids and offers. Both lists are traversed from best price toward worse prices. You can only move forward to the next price. To access a previous value, you must store it yourself or reinitialize the `order_book`.

[_Example:_](#__Example8__) Example usage of `order_book` methods.

## Accessing and Modifying Portfolio Instrument Fields <Anchor :ids="['доступ-и-изменение-полей-инструмента-портфеля']" />

| Function                                                                               | Description                                                                                 |
|----------------------------------------------------------------------------------------|---------------------------------------------------------------------------------------------|
| struct security_fields get_security_fields(const std::string& p, const std::string& s) | Returns the portfolio instrument with portfolio name `p` and [SecKey](params-description.md#s.sec_key) `s`. |
| struct security_fields get_security_fields()                                           | Returns the main instrument of the current portfolio.                                       |
| struct security_fields get_security_fields(const std::string& s)                       | Returns the instrument of the current portfolio with [SecKey](params-description.md#s.sec_key) `s`. |

Methods of `security_fields`:

| Method                                 | Description                                                                 |
|----------------------------------------|-----------------------------------------------------------------------------|
| order_pool orders()                    | Returns the order pool of the portfolio instrument.                         |
| long long sec_type()                   | Returns the "Exchange" of the portfolio instrument.                         |
| std::string sec_key()                  | Returns the "SecKey" of the portfolio instrument.                           |
| int put()                              | Returns the "Put" value of the portfolio instrument.                        |
| double lot_size()                      | Returns the multiplier for converting fractional volumes to integers.       |
| long long pos()                        | Returns the "Curpos" (current position) of the portfolio instrument.        |
| long long count()                      | Returns the "Count" of the portfolio instrument.                            |
| int depth_ob()                         | Returns the "Depth OB" of the portfolio instrument.                         |
| int ob_c_p_t()                         | Returns the "Calc price OB" of the portfolio instrument.                    |
| int ob_t_p_t()                         | Returns the "Trading price OB" of the portfolio instrument.                 |
| int decimals()                         | Returns the "Decimals" setting of the portfolio instrument.                 |
| double d_pg()                          | Returns the "Date pagination" value of the portfolio instrument (expiration date) in epoch format.            |
| std::string client_code()              | Returns the "Client code" of the portfolio instrument.                      |
| bool is_first()                        | Returns the "Is first" flag of the portfolio instrument.                    |
| int on_buy()                           | Returns the "On buy" value of the portfolio instrument.                     |
| int leverage()                         | Returns the "Leverage" of the portfolio instrument.                         |
| std::string sec_board()                | Returns the "SecBoard" of the portfolio instrument.                         |
| std::string sec_code()                 | Returns the "SecCode" of the portfolio instrument.                          |
| int count_type()                       | Returns the "Count type" of the portfolio instrument.                       |
| double k()                             | Returns the "k" value of the portfolio instrument.                          |
| bool sle()                             | Returns the "SLE" flag of the portfolio instrument.                         |
| double sl()                            | Returns the "SL" (stop loss) of the portfolio instrument.                    |
| double tp()                            | Returns the "TP" (take profit) of the portfolio instrument.                  |
| double k_sl()                          | Returns the "k_sl" value of the portfolio instrument.                       |
| bool te()                              | Returns the "TE" flag of the portfolio instrument.                          |
| int timer()                            | Returns the "Timer" value of the portfolio instrument.                      |
| int ratio_sign()                       | Returns the "Ratio sign" of the portfolio instrument.                       |
| int ratio_type()                       | Returns the "Ratio type" of the portfolio instrument.                       |
| double ratio_b()                       | Returns the "Ratio" for calculating buys of the portfolio instrument.       |
| double ratio_s()                       | Returns the "Ratio" for calculating sells of the portfolio instrument.      |
| double percent_of_quantity()           | Returns the "Percent of quantity" of the portfolio instrument.              |
| double fin_res_mult()                  | Returns the "Fin res multiplier" of the portfolio instrument.               |
| int comission_sign()                   | Returns the "Commission type" of the portfolio instrument.                  |
| double comission()                     | Returns the "Commission" of the portfolio instrument.                       |
| bool mm()                              | Returns the "MM" flag of the portfolio instrument.                          |
| bool move_limits()                     | Returns the "FUT move limits" of the portfolio instrument.                  |
| bool move_limits1()                    | Returns the "SPOT move limits" of the portfolio instrument.                 |
| int depth_ob()                         | Returns the "Depth OB" of the portfolio instrument.                          |
| int ob_c_p_t()                         | Returns the "Calc price OB" of the portfolio instrument.                     |
| int ob_t_p_t()                         | Returns the "Trading price OB" of the portfolio instrument.                  |
| double mc_level_to0()                  | Returns the "Level to0" of the portfolio instrument.                        |
| double mc_level_close()                | Returns the "Level close" of the portfolio instrument.                      |
| long long max_trans_musec()            | Returns the "Max trans time" of the portfolio instrument.                   |
| long long ban_period()                 | Returns the "Ban period" of the portfolio instrument.                       |
| void set_count(long long v)            | Sets the "Count" of the portfolio instrument to `v`.                        |
| void set_depth_ob(int v)               | Sets the "Depth OB" of the portfolio instrument to `v`.                     |
| void set_ob_c_p_t(int v)               | Sets the "Calc price OB" of the portfolio instrument to `v`.                |
| void set_ob_t_p_t(int v)               | Sets the "Trading price OB" of the portfolio instrument to `v`.             |
| void set_decimals(int v)               | Sets the "Decimals" of the portfolio instrument to `v`.                     |
| void set_client_code(const std::string& v) | Sets the "Client code" of the portfolio instrument to `v`.              |
| void set_on_buy(int v)                 | Sets the "On buy" of the portfolio instrument to `v`.                       |
| void set_leverage(int v)               | Sets the "Leverage" of the portfolio instrument to `v`.                     |
| void set_count_type(int v)             | Sets the "Count type" of the portfolio instrument to `v`.                   |
| void set_k(double v)                   | Sets the "k" of the portfolio instrument to `v`.                            |
| void set_sle(bool v)                   | Sets the "SLE" of the portfolio instrument to `v`.                          |
| void set_sl(double v)                  | Sets the "SL" (stop loss) of the portfolio instrument to `v`.               |
| void set_tp(double v)                  | Sets the "TP" (take profit) of the portfolio instrument to `v`.             |
| void set_k_sl(double v)                | Sets the "k_sl" of the portfolio instrument to `v`.                         |
| void set_te(bool v)                    | Sets the "TE" of the portfolio instrument to `v`.                           |
| void set_timer(int v)                  | Sets the "Timer" of the portfolio instrument to `v`.                        |
| void set_ratio_sign(int v)             | Sets the "Ratio sign" of the portfolio instrument to `v`.                   |
| void set_ratio_type(int v)             | Sets the "Ratio type" of the portfolio instrument to `v`.                   |
| void set_percent_of_quantity(double v) | Sets the "Percent of quantity" of the portfolio instrument to `v`.          |
| void set_fin_res_mult(double v)        | Sets the "Fin res multiplier" of the portfolio instrument to `v`.           |
| void set_comission_sign(int v)         | Sets the "Commission type" of the portfolio instrument to `v`.              |
| void set_comission(double v)           | Sets the "Commission" of the portfolio instrument to `v`.                   |
| void set_mm(bool v)                    | Sets the "MM" of the portfolio instrument to `v`.                           |
| void set_move_limits(bool v)           | Sets the "FUT move limits" of the portfolio instrument to `v`.              |
| void set_move_limits1(bool v)          | Sets the "SPOT move limits" of the portfolio instrument to `v`.             |
| void set_depth_ob(int v)               | Sets the "Depth OB" of the portfolio instrument to `v`.            |
| void set_ob_c_p_t(int v)               | Sets the "Calc price OB" of the portfolio instrument to `v`.       |
| void set_ob_t_p_t(int v)               | Sets the "Trading price OB" of the portfolio instrument to `v`.    |
| void set_mc_level_to0(double v)        | Sets the "Level to0" of the portfolio instrument to `v`.                    |
| void set_mc_level_close(double v)      | Sets the "Level close" of the portfolio instrument to `v`.                  |
| void set_max_trans_musec(long long v)  | Sets the "Max trans time" of the portfolio instrument to `v`.               |
| void set_ban_period(long long v)       | Sets the "Ban period" of the portfolio instrument to `v`.                   |

Methods of `order_pool`:

| Method             | Description                                                                                                                                   |
|--------------------|-----------------------------------------------------------------------------------------------------------------------------------------------|
| bool has_next()    | Returns whether there is another order in the order list.                                                                                     |
| order_item next()  | Returns the current order (throws `std::out_of_range` if none exists) and advances the pointer to the next order in the list.                  |

Conceptually, `order_pool` acts as an iterator over the list of orders of a portfolio instrument. You can only move forward to the next order. To access a previous one, store it yourself or reinitialize the `order_pool`.

Fields of `order_item`:

| Name        | Type       | Description                |
|-------------|------------|----------------------------|
| price       | double     | Price                      |
| amount      | long long  | Quantity                   |
| amount_rest | long long  | Remaining quantity         |
| dir         | int        | Direction                  |
| status      | int        | Status                     |

`order_item` represents an order created by the robot. Possible values for `dir` and `status` are defined in constants.

[_Example:_](#__Example9__) Example usage of `order_pool` and `order_item`.

## Accessing and Modifying Portfolio Fields <Anchor :ids="['portfolio-field-access']" />

| Function                                             | Description                                |
|------------------------------------------------------|--------------------------------------------|
| struct portfolio get_portfolio(const std::string& p) | Returns the portfolio with name `p`.       |
| struct portfolio get_portfolio()                     | Returns the current portfolio.             |

Methods of `portfolio`:

| Method                                                      | Description                                                                 |
|-------------------------------------------------------------|-----------------------------------------------------------------------------|
| void restart_sec_iter()                                     | Initializes the iterator. (For a single portfolio, nested iterators cannot be used. The iteration order of instruments is **not** defined.) |
| bool has_next_sec()                                         | Returns whether there are more instruments in the portfolio instrument list. |
| security_fields next_sec()                                  | Returns the next instrument in the portfolio. (See [iteration example](#__Example3__)). The iteration order is **not** defined and does not depend on instrument addition order or settings. |
| deal_item deal(const std::string& s)                        | Returns the trade for the instrument with SecKey `s` (available only in Trade formula, i.e., at the moment of trade execution). If no trade occurred for this instrument, both `amount` and `price` will be zero. |
| deal_item deal(const security_fields& sf)                   | Returns the trade for the instrument `sf` (available only in Trade formula). If no trade occurred for this instrument, both `amount` and `price` will be zero. |
| deal_item deal() <Anchor hide :ids="['__last_deal__']" />  | get last trade for portfolio financial instruments, if no trades occurred, then `amount` and `price` will be zero |
| struct security_fields security_field(const std::string& s) | Returns the instrument of this portfolio with SecKey `s`. |
| struct security_fields security_field()                     | Returns the main instrument of the current portfolio. |
| std::map<std::string, double>& data()                       | Dictionary for storing user-defined values. **Not persisted** when the robot is stopped. |
| const user_value& uf0()                                     | Returns user-defined field #0. (User fields are not used by the built-in algorithm.) |
| ...                                                         | ...                                                                         |
| const user_value& uf19()                                    | Returns user-defined field #19. (User fields are not used by the built-in algorithm.) |
| std::string name()                                          | Returns "Name" of the portfolio.                                            |
| int decimals()                                              | Returns "Decimals" of the portfolio.                                        |
| std::string comment()                                       | Returns "Comment" of the portfolio.                                         |
| std::string color()                | Returns "Color" of the portfolio in hex format [valid CSS color](https://www.w3schools.com/colors/default.asp). |
| bool re_sell()                      | Returns "re_sell" of the portfolio.                                                                           |
| bool re_buy()                       | Returns "re_buy" of the portfolio.                                                                            |
| bool use_tt()                       | Returns "Use timetable" of the portfolio.                                                                     |
| int portfolio_type()                | Returns "Type" of the portfolio.                                                                              |
| int shift_mode()                                            | get "Shift mode" of the portfolio                                                                                |
| int v_side()                                                | get "v_side" of the portfolio                                                                                 |
| int calc_method()                                            | get "Calculation method" of the portfolio                                                                                 |
| long long v_in_l()                  | Returns "v_in_left" of the portfolio.                                                                         |
| long long v_in_r()                  | Returns "v_in_right" of the portfolio.                                                                        |
| long long v_out_l()                 | Returns "v_out_left" of the portfolio.                                                                        |
| long long v_out_r()                 | Returns "v_out_right" of the portfolio.                                                                       |
| long long v_min()                   | Returns "v_min" of the portfolio.                                                                             |
| long long v_max()                   | Returns "v_max" of the portfolio.                                                                             |
| double k()                          | Returns "K" of the portfolio.                                                                                 |
| double k1()                         | Returns "K1" of the portfolio.                                                                                |
| double k2()                         | Returns "K2" of the portfolio.                                                                                |
| double tp()                         | Returns "TP" of the portfolio.                                                                                |
| double x()                                                  | get "X" of the portfolio                                                                                   |
| bool equal_prices()                 | Returns "Equal prices" of the portfolio.                                                                      |
| bool always_limits_timer()          | Returns "Always timer" of the portfolio.                                                                      |
| double lim_s()                      | Returns "Lim_Sell" of the portfolio.                                                                          |
| double lim_b()                      | Returns "Lim_Buy" of the portfolio.                                                                           |
| double delta()                      | Returns "Delta" of the portfolio.                                                                             |
| double first_delta()                | Returns "First delta" of the portfolio.                                                                       |
| long long mkt_volume()              | Returns  "Market volume" of the portfolio.                                                                     |
| int type_trade()                    | Returns  "Type trade" of the portfolio.                                                                        |
| int price_type()                    | Returns  "Type price" of the portfolio.                                                                        |
| bool simply_first()                 | Returns  "Simply first" of the portfolio.                                                                      |
| bool maker()                           | Returns the "Only maker" flag of the portfolio.                  |
| bool quote()                        | Returns  "Quote" of the portfolio.                                                                             |
| double percent()                    | Returns  "Percent" of the portfolio.                                                                           |
| int timer()                         | Returns  "Limits timer" of the portfolio.                                                                      |
| bool to0()                          | Returns  "To0" of the portfolio.                                                                               |
| bool virtual_0_pos()                | Returns  "Virt 0 pos" of the portfolio.                                                                        |
| double opened()                     | Returns  "Opened" of the portfolio.                                                                            |
| double opened_comission()           | Returns  "Commission sum" of the portfolio.                                                                    |
| double fin_res_wo_c()               | Returns  "Fin res wo C" of the portfolio.                                                                      |
| double fin_res()                    | Returns  "Fin res" of the portfolio.                                                                           |
| long long pos()                     | Returns  "Pos" of the portfolio.                                                                               |
| int n_perc_fill()                   | Returns  "n_perc_fill" of the portfolio.                                                                       |
| int max_not_hedged()                | Returns  "Max not hedged" of the portfolio.                                                                    |
| double return_first()               | Returns  "Return first" of the portfolio.                                                                      |
| double price_check()                | Returns  "Price check" of the portfolio.                                                                       |
| int hedge_after()                   | Returns  "Hedge (sec)" of the portfolio.                                                                       |
| long long overlay()                 | Returns  "Overlay" of the portfolio.                                                                           |
| double ext_field1()                 | Returns  "Extra field#1" of the portfolio.                                                                     |
| double ext_field2()                 | Returns  "Extra field#2" of the portfolio.                                                                     |
| double sell()                       | Returns  "Sell" of the portfolio.                                                                              |
| double buy()                        | Returns  "Buy" of the portfolio.                                                                               |
| double price_s()                    | Returns  "Price_s" of the portfolio.                                                                           |
| double price_b()                    | Returns  "Price_b" of the portfolio.                                                                           |
| bool is_sell_ok()                   | Checks validity of  "Sell" of the portfolio.                                                                   |
| bool is_buy_ok()                   | Checks validity of  "Buy" of the portfolio.                                                     |
| bool is_price_s_ok                  | Checks validity of  "Price_s" of the portfolio.                                                 |
| bool is_price_b_ok                  | Checks validity of  "Price_b" of the portfolio.                                                 |
| void set_uf0(const user_value& v)   | Sets user-defined field #0. (User fields are not used by the built-in algorithm.)              |
| ...                                 | ...                                                                                           |
| void set_uf19(const user_value& v)  | Sets user-defined field #19. (User fields are not used by the built-in algorithm.)             |
| void set_decimals(int v)            | Sets  "Decimals" of the portfolio to `v`.                                                       |
| void set_comment(const std::string& v) | Sets  "Comment" of the portfolio to `v`.                                                    |
| void set_color(const std::string& v)   | Sets  "Color" of the portfolio to `v` (hex format [valid CSS color](https://www.w3schools.com/colors/default.asp)). |
| void set_re_sell(bool v)            | Sets  "re_sell" of the portfolio to `v`.                                                        |
| void set_re_buy(bool v)             | Sets  "re_buy" of the portfolio to `v`.                                                         |
| void set_use_tt(bool v)             | Sets  "Use timetable" of the portfolio to `v`.                                                  |
| void set_portfolio_type(int v)      | Sets  "Type" of the portfolio to `v`.                                                           |
| void set_v_side(int v)                                      | change "v_side" of the portfolio of the portfolio to `v`                                                                   |
| void set_v_in_l(long long v)        | Sets  "v_in_left" of the portfolio to `v`.                                                      |
| void set_v_in_r(long long v)        | Sets  "v_in_right" of the portfolio to `v`.                                                     |
| void set_v_out_l(long long v)       | Sets  "v_out_left" of the portfolio to `v`.                                                     |
| void set_v_out_r(long long v)       | Sets  "v_out_right" of the portfolio to `v`.                                                    |
| void set_v_min(long long v)         | Sets  "v_min" of the portfolio to `v`.                                                          |
| void set_v_max(long long v)         | Sets  "v_max" of the portfolio to `v`.                                                          |
| void set_k(double v)                | Sets  "K" of the portfolio to `v`.                                                              |
| void set_k1(double v)               | Sets  "K1" of the portfolio to `v`.                                                             |
| void set_k2(double v)               | Sets  "K2" of the portfolio to `v`.                                                             |
| void set_tp(double v)               | Sets  "TP" of the portfolio to `v`.                                                             |
| void set_x(double v)                                        | change "X" of the portfolio of the portfolio to `v`                                                                     |
| void set_equal_prices(bool v)       | Sets  "Equal prices" of the portfolio to `v`.                                                   |
| void set_always_limits_timer(bool v)| Sets  "Always timer" of the portfolio to `v`.                                                   |
| void set_lim_s(double v)            | Sets  "Lim_Sell" of the portfolio to `v`.                                                       |
| void set_lim_b(double v)            | Sets  "Lim_Buy" of the portfolio to `v`.                                                        |
| void set_delta(double v)            | Sets  "Delta" of the portfolio to `v`.                                                          |
| void set_first_delta(double v)      | Sets  "First delta" of the portfolio to `v`.                                                    |
| void set_mkt_volume(long long v)    | Sets  "Market volume" of the portfolio to `v`.                                                  |
| void set_type_trade(int v)          | Sets  "Type trade" of the portfolio to `v`.                                                     |
| void set_price_type(int v)          | Sets  "Type price" of the portfolio to `v`.                                                     |
| void set_maker(bool v)                 | Sets "Only maker" of the portfolio to `v`.                   |
| void set_simply_first(bool v)       | Sets  "Simply first" of the portfolio to `v`.                                                   |
| void set_quote(bool v)              | Sets  "Quote" of the portfolio to `v`.                                                          |
| void set_percent(double v)          | Sets  "Percent" of the portfolio to `v`.                                                        |
| void set_timer(int v)               | Sets  "Limits timer" of the portfolio to `v`.                                                   |
| void set_to0(bool v)                | Sets  "To0" of the portfolio to `v`.                                                            |
| void set_virtual_0_pos(bool v)      | Sets  "Virt 0 pos" of the portfolio to `v`.                                                     |
| void set_opened(double v)           | Sets  "Opened" of the portfolio to `v`.                                                         |
| void set_opened_comission(double v) | Sets  "Commission sum" of the portfolio to `v`.                                                 |
| void set_n_perc_fill(int v)         | Sets  "n_perc_fill" of the portfolio to `v`.                                                    |
| void set_max_not_hedged(int v)      | Sets  "Max not hedged" of the portfolio to `v`.                                                 |
| void set_return_first(double v)     | Sets  "Return first" of the portfolio to `v`.                                                   |
| void set_price_check(double v)      | Sets  "Price check" of the portfolio to `v`.                                                    |
| void set_hedge_after(int v)         | Sets  "Hedge (sec)" of the portfolio to `v`.                                                    |
| void set_overlay(long long v)       | Sets  "Overlay" of the portfolio to `v`.                                                        |

To access "user fields" by index, arrays are available: <Anchor :ids="['user-fields']"/>
```C
typedef const user_value& (portfolio::*gUF)() const;
static const gUF uf[] = {&portfolio::uf0, &portfolio::uf1, &portfolio::uf2, &portfolio::uf3, &portfolio::uf4,
                         &portfolio::uf5, &portfolio::uf6, &portfolio::uf7, &portfolio::uf8, &portfolio::uf9,
                         &portfolio::uf10, &portfolio::uf11, &portfolio::uf12, &portfolio::uf13, &portfolio::uf14,
                         &portfolio::uf15, &portfolio::uf16, &portfolio::uf17, &portfolio::uf18, &portfolio::uf19};

typedef void (portfolio::*sUF)(const user_value&);
static const sUF set_uf[] = {&portfolio::set_uf0, &portfolio::set_uf1, &portfolio::set_uf2, &portfolio::set_uf3, &portfolio::set_uf4,
                             &portfolio::set_uf5, &portfolio::set_uf6, &portfolio::set_uf7, &portfolio::set_uf8, &portfolio::set_uf9,
                             &portfolio::set_uf10, &portfolio::set_uf11, &portfolio::set_uf12, &portfolio::set_uf13, &portfolio::set_uf14,
                             &portfolio::set_uf15, &portfolio::set_uf16, &portfolio::set_uf17, &portfolio::set_uf18, &portfolio::set_uf19};
```

[_Example:_](#__Example6__) Example of accessing and modifying "user fields" by index.

Fields of `deal_item`:

| Name   | Type       | Description                                                |
|--------|------------|------------------------------------------------------------|
| price  | double     | Weighted average price of the trade.                       |
| amount | long long  | Total trade volume in lots.                                |
| dir    | int        | Trade direction: `1` – buy, `2` – sell.                    |
| is_first      | bool       | [Is first](params-description.md#s.is_first) of financial instrument |
| sec_key      | std::string       | [SecKey](params-description.md#s.sec_key) of financial instrument |
| did      | long long       | internal unique identifier of the deal, different from `0` only for the [deal()](c-api.md#__last_deal__) method |

Constructors of `user_value`:

| Constructor                                        | Description                                                               |
|----------------------------------------------------|---------------------------------------------------------------------------|
| user_value()                                       | Creates an empty user-defined value.                                      |
| user_value(double value, const std::string& caption)| Creates a user-defined value with the specified value and caption.        |
| user_value(double value)                           | Creates a user-defined value with the specified value only.               |
| user_value(const std::string& caption)             | Creates a user-defined value with the specified caption only.             |

Methods of `user_value`:

| Method                                       | Description                                                               |
|----------------------------------------------|---------------------------------------------------------------------------|
| double value() const                         | Returns the value.                                                        |
| void set_value(double value)                 | Sets the value.                                                           |
| bool has_value() const                       | Checks whether a value is set.                                            |
| std::string caption() const                  | Returns the caption.                                                      |
| void set_caption(const std::string& caption) | Sets the caption.                                                         |
| bool has_caption() const                     | Checks whether a caption is set.                                          |
| user_value& operator=(const user_value& v)   | Copy operator. Only non-empty values are copied.                          |

[_Example:_](#__Example2__) Example usage of the `user_value` structure.

## Accessing and Modifying Positions of a Transaction Connection

| Function                                               | Description                            |
|--------------------------------------------------------|----------------------------------------|
| struct connection get_connection(const std::string& c) | Returns the connection with name `c`.  |

Methods of `connection`:

| Method                              | Description                                                                                                                    |
|-------------------------------------|--------------------------------------------------------------------------------------------------------------------------------|
| sec_item sec(const std::string& s)  | Returns position information for a security on the exchange (use [SecCode](params-description.md#pos-sec-code)).    |
| coin_item sec(const std::string& s) | Returns balance information for a currency on the exchange (use [Currency](params-description.md#pos-currency)).      |
| bool is_active()                    | Returns whether the connection to the exchange is active.                                                                      |

Methods of `sec_item`:

| Method                        | Description                                |
|-------------------------------|--------------------------------------------|
| long long pos()               | Returns the "Pos" field of the security.   |
| long long robot_pos()         | Returns the "Robot pos" field of the security. |
| double mark_price()           | Returns the "Mark. price" field of the security. |
| double liq_price()            | Returns the "Liq. price" field of the security. |
| long long pos_lag()           | Returns the "Pos lag" field of the security. |
| bool pos_eq()                 | Returns the "Check equality" field of the security. |
| bool tgr()                    | Returns the "Tgr notify" field of the security. |
| void set_pos_lag(long long v) | Sets the "Pos lag" field of the security to `v`. |
| void set_pos_eq(bool v)       | Sets the "Check equality" field of the security to `v`. |
| void set_tgr(bool v)          | Sets the "Tgr notify" field of the security to `v`. |

Methods of `coin_item`:

| Method                     | Description                               |
|----------------------------|-------------------------------------------|
| double pos()               | Returns the "Pos" (or "Limit") field of the currency. |
| double robot_pos()         | Returns the "Robot pos" field of the currency. |
| double pos_lag()           | Returns the "Pos lag" field of the currency. |
| bool pos_eq()              | Returns the "Check equality" field of the currency. |
| bool tgr()                 | Returns the "Tgr notify" field of the currency. |
| void set_pos_lag(double v) | Sets the "Pos lag" field of the currency to `v`. |
| void set_pos_eq(bool v)    | Sets the "Check equality" field of the currency to `v`. |
| void set_tgr(bool v)       | Sets the "Tgr notify" field of the currency to `v`. |

## Additional Classes, Structures, Functions, and Constants

### Constants

| Name           | Type        | Value/Description                                                                 |
|----------------|-------------|-----------------------------------------------------------------------------------|
| BUY            | int         | 1, trading direction – buy.                                                       |
| SELL           | int         | 2, trading direction – sell.                                                      |
| FREE           | int         | 0, order inactive.                                                                |
| ADDING         | int         | 1, order submitted to the exchange.                                               |
| RUNNING        | int         | 2, confirmation received that the order is active.                                |
| DELETING       | int         | 4, order cancellation submitted to the exchange.                                  |
| FIRST_DELETING | int         | 5, cancellation of a quoting order submitted to the exchange.                     |
| SL_DELETING    | int         | 6, cancellation of a stop order submitted to the exchange.                        |
| MOVING         | int         | 7, modification request for an order submitted to the exchange.                   |
| ADD_ERROR      | int         | 99, order placement error.                                                        |
| TRADING_HALT   | int         | 0, order placement and cancellation disabled.                                     |
| <Anchor hide :ids="['__trading_can_place__']"/>TRADING_CAN_PLACE  | int | 1, order placement allowed.                       |
| <Anchor hide :ids="['__trading_can_cancel__']"/>TRADING_CAN_CANCEL | int | 2, order cancellation allowed.                   |
| MARKET_DATA_OFFLINE   | int   | 0, market data connection for the instrument is offline.                          |
| <Anchor hide :ids="['__market_data_bests_online__']"/>MARKET_DATA_BESTS_ONLINE | int | 1, market data connection with best bid/ask is online. |
| <Anchor hide :ids="['__market_data_ob_online__']"/>MARKET_DATA_OB_ONLINE       | int | 2, market data connection with order books is online. |
| NAME           | std::string | Name of the current portfolio.                                                     |
| <Anchor hide :ids="['__null_value__']"/>NULL_VALUE     | long long   | Empty value for numeric fields, equal to `-(1 << 53)`. |

### Functions

| Function                                                                                         | Description                                                                 |
|-------------------------------------------------------------------------------------------------|-----------------------------------------------------------------------------|
| long long nanosec_date_time()                                                                   | Returns the current epoch time in nanoseconds in UTC time zone                              |
| struct tm global_tm()                                                                           | Returns the current local time on the server.                                            |
| day_time get_day_time()                                                                         | Returns the current local time of day on the server.                                            |
| void log_info(const std::string& msg) <Anchor hide :ids="['cpp-debug-functions']" />            | Sends a log message with level INFO.                                        |
| void log_warn(const std::string& msg)                                                           | Sends a log message with level WARNING.                                     |
| void log_error(const std::string& msg)                                                          | Sends a log message with level ERROR.                                       |
| void log_show(const std::string& msg) <Anchor hide :ids="['cpp-log-show']" />                      | Send a message with the INFO level to the log; this message will be displayed in the [`Robot logs`] widget (interface.md#robot_logs)      |
| <Anchor :ids="['__tgr_notify__']"/> bool tgr_notify(int slot, const std::string& msg, int timeout) | Sends a log message with level NOTIFICATION and a Telegram alert. Messages must not be sent more frequently than once per `timeout` seconds (`[10, 2000000000]`). The `slot` parameter is the notification slot ID (`[0, 4]`) for which the timeout will be applied. |

### Structures

The `day_time` structure (time of day in hours, minutes, seconds): <Anchor :ids="['day_time']"/>

| Constructor                    | Description                                         |
|--------------------------------|-----------------------------------------------------|
| day_time()                     | Creates an object with time `00:00:00`.             |
| day_time(int h, int m, int s)  | Creates an object with time `h:m:s`.                |
| day_time(const day_time& dt)   | Copy constructor.                                   |

| Field | Type | Description                      |
|-------|------|----------------------------------|
| h     | int  | Hours (`0` to `23`).             |
| m     | int  | Minutes (`0` to `59`).           |
| s     | int  | Seconds (`0` to `59`).           |

| Function/Operator                                | Description                                                 |
|--------------------------------------------------|-------------------------------------------------------------|
| int to_sec() const                               | Returns the time in seconds, i.e., `h * 3600 + m * 60 + s`. |
| bool operator<(const day_time& a, const day_time& b)  | Operator `<`.                                               |
| bool operator<=(const day_time& a, const day_time& b) | Operator `<=`.                                              |
| bool operator>(const day_time& a, const day_time& b)  | Operator `>`.                                               |
| bool operator>=(const day_time& a, const day_time& b) | Operator `>=`.                                              |
| bool operator==(const day_time& a, const day_time& b) | Operator `==`.                                              |
| bool operator!=(const day_time& a, const day_time& b) | Operator `!=`.                                              |

[_Example:_](#__Example4__) Example of using the `day_time` structure.

### Classes

**Important:** All classes described below belong to the `timers` namespace.

Class `timer` (measures time intervals not shorter than the specified nanoseconds): <Anchor hide :ids="['timers']"/>

| Constructor                                                      | Description                                                                 |
|------------------------------------------------------------------|-----------------------------------------------------------------------------|
| timer(unsigned long long timeout, bool initialized = false)      | Creates an object with a timer interval of `timeout` nanoseconds. If `initialized` is true, the start time is set to the current time; otherwise, the start time is undefined and the first `timeout` will trigger immediately. |

| Function/Method | Description                                                                 |
|-----------------|-----------------------------------------------------------------------------|
| bool tick()     | If at least `timeout` nanoseconds have passed since the last call, returns true and updates the last call time. |

Class `day_timer` (measures daily intervals and triggers no earlier than at the specified time):

| Constructor                                                        | Description                                                                 |
|--------------------------------------------------------------------|-----------------------------------------------------------------------------|
| day_timer(int h, int m, int s, bool initialized = false)           | Creates an object with a trigger time set to the next day no earlier than `h:m:s`. If `initialized` is true, the start time is set to the current time; otherwise, the start time is undefined and the first timeout may trigger without a day change. |
| day_timer(int h, int m, bool initialized = false)                  | Creates an object with a trigger time set to the next day no earlier than `h:m:00`. If `initialized` is true, the start time is set to the current time; otherwise, the start time is undefined and the first timeout may trigger without a day change. |
| day_timer(const [day_time](#day_time)& dt, bool initialized = false)| Creates an object with a trigger time set to the next day no earlier than `dt`. If `initialized` is true, the start time is set to the current time; otherwise, the start time is undefined and the first timeout may trigger without a day change. |

| Function/Method | Description                                                                 |
|-----------------|-----------------------------------------------------------------------------|
| bool tick()     | If the day has changed and the current time is greater than or equal to the specified time, returns true and updates the stored day. |

[_Example:_](#__Example7__) Examples of using the `timer` and `day_timer` classes.

### Option Functions

#### _“Smart” Functions_

**double S_delta(const std::string& s, double rate = 0)**  
**double P_delta(const std::string& p, double rate = 0)**  
Calculates the delta of an instrument or a portfolio with refinancing rate `rate` (specified in percent).

**double S_gamma(const std::string& s, double rate = 0)**  
**double P_gamma(const std::string& p, double rate = 0)**  
Calculates the gamma of an instrument or a portfolio with refinancing rate `rate` (specified in percent).

**double S_vega(const std::string& s, double rate = 0)**  
**double P_vega(const std::string& p, double rate = 0)**  
Calculates the vega of an instrument or a portfolio with refinancing rate `rate` (specified in percent).

**double S_theta(const std::string& s, double rate = 0)**  
**double P_theta(const std::string& p, double rate = 0)**  
Calculates the theta of an instrument or a portfolio with refinancing rate `rate` (specified in percent).

**double S_iv(const std::string& s, double rate = 0)**  
**double P_iv(const std::string& p, double rate = 0)**  
Calculates the implied volatility of an option or a portfolio with refinancing rate `rate` (specified in percent).

**double S_price(const std::string& s, double rate = 0)**  
Calculates the fair price of an option with refinancing rate `rate` (specified in percent).

Arguments for the functions above:

| Name  | Description                      |
|-------|----------------------------------|
| s     | SecKey of the instrument.        |
| p     | Portfolio name.                  |
| rate  | Refinancing rate, in percent.    |


#### _“Simple” Functions_

**double C(double futPrice, double strike, double expDate, double iv, double rate = 0)**  
Calculates the fair price of a `call` option.

**double P(double futPrice, double strike, double expDate, double iv, double rate = 0)**  
Calculates the fair price of a `put` option.

**double CDELTA(double futPrice, double strike, double expDate, double iv, double rate = 0)**  
Calculates the delta of a `call` option.

**double PDELTA(double futPrice, double strike, double expDate, double iv, double rate = 0)**  
Calculates the delta of a `put` option.

**double CGAMMA(double futPrice, double strike, double expDate, double iv, double rate = 0)**  
Calculates the gamma of a `call` option.

**double PGAMMA(double futPrice, double strike, double expDate, double iv, double rate = 0)**  
Calculates the gamma of a `put` option.

**double CVEGA(double futPrice, double strike, double expDate, double iv, double rate = 0)**  
Calculates the vega of a `call` option.

**double PVEGA(double futPrice, double strike, double expDate, double iv, double rate = 0)**  
Calculates the vega of a `put` option.

**double CTHETA(double futPrice, double strike, double expDate, double iv, double rate = 0)**  
Calculates the theta of a `call` option.

**double PTHETA(double futPrice, double strike, double expDate, double iv, double rate = 0)**  
Calculates the theta of a `put` option.

**double CIV(double futPrice, double strike, double expDate, double call, double rate = 0)**  
Calculates the implied volatility of a `call` option.

**double PIV(double futPrice, double strike, double expDate, double put, double rate = 0)**  
Calculates the implied volatility of a `put` option.

Arguments for the functions above:

| Name     | Description                                 |
|----------|---------------------------------------------|
| futPrice | Price of the underlying asset.              |
| strike   | Option strike price.                        |
| expDate  | Option expiration date in epoch format.     |
| iv       | Implied volatility.                         |
| call/put | Option price.                               |
| rate     | Refinancing rate, in percent.               |

## Indicators, Mathematical Statistics, and Collections <Anchor :ids="['indicators-docs']"/>

### General Provisions

#### Specifics of Objects Used for Indicator Calculation

Indicators are calculated using objects of the same-named classes. Since objects are created inside functions, to avoid recreating and reinitializing them each time, they should always be created as `static`.   If indicator calculation requires historical data and the current history is shorter than the specified `length`), the actual number of available historical values will be used instead.

All "formulas" in the robot are recalculated on any update to the order book of any portfolio instrument, and once per second. You can attempt to add values for indicator recalculation quite frequently. A new value will be considered and trigger a recalculation only if:  

$[\frac{t}{\mathit{timeframe}}] \times \mathit{timeframe} > t_{last}$  

where:  
- $t$ = current time,  
- $\mathit{timeframe}$ = timeframe used for the indicator,  
- $t_{last}$ = time of the last value currently used in indicator calculation.  

Effectively, the indicator is built using the "opening price" of values on the selected timeframe.  

**Important:** All indicator history is stored only in RAM. Upon robot restart, the history will be lost and must be rebuilt from scratch. Therefore, it is strongly recommended not to use long timeframes, as rebuilding the history may take considerable time. 

**Important:** All classes described below belong to the `indicators` namespace.  

[_Examples of using indicators in user code._](#__Example5__)

#### Saving Indicator Values and Collections Between Robot Restarts

Indicators are calculated based on certain prices that are stored in queues. Queues reside in RAM, which means that all queues are lost when the robot is shut down.

To prevent queues from being lost on robot restart, the ability to create queues directly in `shared memory` has been added. This solution remains the fastest in terms of performance, as there are no additional overheads for separate data saving.

Collections described in this section, just like indicators, are created directly in `shared memory`.

This solution allows the robot to survive restarts seamlessly, since all data for indicator queues and collections are stored in `shared memory`. When the robot is shut down, nothing will happen to this data: when you start the robot and it calls the constructor of an indicator or collection upon formula invocation, the data will be loaded back from the corresponding memory region.

##### Implementation Details

<Anchor hide :ids="['shared-memory']"/>
1. To place indicator queues and collections in `shared memory`, the constructors of all indicators and collections have the following optional parameters:
    |Type|Name|Description|
    |---|---|---|---|
    |`const std::string&`|`key`| Unique name of the indicator/collection. If not specified or left empty, queues will be placed in RAM, not in `shared memory`. For collections, it is not allowed to omit or leave empty. The length cannot exceed `32` characters, can only consist of Latin alphabet letters (lowercase and uppercase), digits, and the underscore character; otherwise, a `std::invalid_argument` exception will be thrown |
    |`bool`|`load`| Load data from `shared memory`. Default is `true` for both "production" mode and formula testing (`#ifdef DEBUG`) |
    |`bool`|`save`| Save data to `shared memory`. Default is `true` for "production" mode and `false` for formula testing (`#ifdef DEBUG`). If `true` and `key` is not empty, the queue/collection will be placed in `shared memory` |
   
   By default: in "production" mode, the robot loads indicator queues and collections from the specified `shared memory` region and uses this data; additionally, new data is saved to `shared memory`. In formula testing mode (`#ifdef DEBUG`), data is loaded from `shared memory`, meaning that when modifying a formula, it can be tested on already accumulated data rather than on an empty queue/collection. By default, new data obtained during testing is not saved back to `shared memory` to avoid corrupting the "production" queue/collection via concurrent writes.
   
   **Important!** This is only the default behavior; you can change it by setting the `save` and `load` parameter values.
   
2. Automatic removal of old unused indicators/collections placed in `shared memory` has been implemented. Data is removed from `shared memory`:
   - When a portfolio or robot is deleted;
   - For indicators NOT currently used in portfolios — after `72` hours without updates to that indicator;
   - For collections NOT currently used in portfolios — after `72` hours without updates or access to these collections.
3. The ability to view the current list of indicators whose queues are placed in `shared memory`, as well as collections, has been implemented, along with the ability to remove unused indicators/collections from `shared memory`.


##### Limitations

1. Only data from indicator queues and collections in `shared memory` will survive restarts. If any data was stored in any data structures in RAM (e.g., `std::vector` or `std::map`, or anything else), those data will NOT be preserved!
   For this reason, it is strongly recommended to use ready-made indicators (rather than writing your own) and, if it is important not to lose data on robot restart, to save all important data in "user fields" and collections in `shared memory`.
2. This implementation will NOT survive moving the robot from server to server and server reboots, but these operations are very rare and always coordinated with the user.
3. Within one robot, one portfolio, and one saveable-to-`shared memory` indicator/collection type, the indicator/collection name cannot be used twice (to prevent multiple indicators/collections from concurrently writing to the same memory region).
4. Each robot has a limit on the number of indicators/collections created in `shared memory` (by default, it is `400`; exceeding the limit will throw a `std::invalid_argument` exception). 
5. **For collections, the string type name is `rq` + `<TEMPLATE_TYPE_SIZE>`, i.e., for example, for the `double` data type, whose size is `8` bytes, the type will be `rq8`. Since different data types can have the same size, it is possible that data was saved for one type, and then the user attempts to load this data for a different type (keeping the old `key` value but changing the template type itself), which will most likely result in reading "garbage" data. It is the user's responsibility to track what was saved and what was subsequently loaded!**


##### Viewing and Deleting Indicator and Collection Values Placed in `shared memory`

| Function                                                                                            | Description                                      |
|----------------------------------------------------------------------------------------------------|--------------------------------------------------|
| std::vector<indicator_info> get_indicators()                                                       | Get the list of saved indicators/collections of the robot in `shared memory` |
| std::pair<bool, indicator_info> get_indicator(const std::string& pname, const std::string& type, const std::string& iname) | Get a saved indicator/collection of the robot in `shared memory` by portfolio name `pname`, indicator/collection type `type`, and indicator/collection name `iname`; if the indicator/collection is not found, the first element of the pair will be `false`, and the second will contain "garbage" |
| bool del_indicator(const std::string& pname, const std::string& type, const std::string& iname)    | Delete an unused saved indicator/collection of the robot in `shared memory` by portfolio name `pname`, indicator/collection type `type`, and indicator/collection name `iname`; returns `true` if such an indicator/collection no longer exists |
| bool del_indicator(const indicator_info& ii)                                                       | Delete an unused saved indicator/collection of the robot in `shared memory`; returns `true` if such an indicator/collection no longer exists |

Fields of `indicator_info`:

| Name       | Type       | Description    |
|------------|------------|----------------|
| name       | std::string    | name of the indicator/collection        |
| type       | std::string    | type of the indicator/collection       |
| portf      | std::string    | portfolio name to which the indicator/collection belongs        |
| long_name  | std::string    | full name of the indicator/collection |
| bool       | used    | whether the indicator/collection is currently used |
| length     | size_t    | length of the indicator or capacity of the collection        |
| timeframe  | size_t    | timeframe of the indicator, not applicable for collections       |
| size       | size_t    | current size of the list of elements used to calculate the indicator, or capacity of the collection       |
| long long  | min_dt    | minimum date/time of the element used to calculate the indicator, in `epoch` format, not applicable for collections|
| long long  | max_dt    | maximum date/time of the element used to calculate the indicator, in `epoch` format, not applicable for collections|
| long long  | last_updated    | date/time of the last update of the indicator or update/access to the collection, in `epoch` format|

Methods of `indicator_info`:

| Method                       | Description                                                                 |
|------------------------------|-----------------------------------------------------------------------------|
| std::string to_str()         | Get a string representation in the format `{type}(name={name}, length={length}, timeframe={timeframe}, size={size}, min_dt={min_dt}, max_dt={max_dt}, last_updated={last_updated}, portf={portf}, used={used})` |

[_Examples of working with indicators and collections placed in `shared memory`._](#__ExampleInd__)

#### Day-of-Week Numbering, `Trading days`, and `schedule` for Indicators

Indicator calculations typically use prices received from the exchange. If a financial instrument trades 24/7, there are usually no issues with price data. However, for instruments with limited trading hours, it is essential to filter incoming data to avoid recalculating indicators on "zero" or "invalid" prices (e.g., during non-trading days and hours, opening auctions, etc.).

To filter such data, indicator objects have `schedule` — this is a filter by time intervals within the day and by days of the week (each time interval can apply to one or several days of the week).

A time interval is:
- a pair of times, i.e., a start time and an end time, both times inclusive;
- a bitmask of days of the week that this interval applies to (if not specified, it equals all seven days of the week).

If none of the `schedule` intervals contained days of the week that this interval applies to upon creation, then `schedule` has a `Trading days` value that is common to all intervals; by default, it equals all seven days of the week. The `Trading days` of an indicator equals the `Trading days` of its `schedule`.

`Trading days` of an interval/`schedule`/indicator is a bitmask of trading days of the week. Days of the week are numbered starting from zero (`0` is Sunday, `1` is Monday, and so on). Trading only on Sunday is `1 << 0` (where `<<` is the left-shift operator), trading only on Monday is `1 << 1`, and so on.

By default, an indicator's `schedule` is empty, meaning no schedule is set and no time filtering is applied. If `schedule` is not empty, it represents a list of non-overlapping time intervals within which the indicator value needs to be calculated.

#### Object `indicators::interval` <Anchor :ids="['cpp-interval']"/>

Constructors of `interval`:

| Constructor                                | Description                                                                 |
|--------------------------------------------|-----------------------------------------------------------------------------|
| interval(day_time b, day_time e)           | Creates a time interval with start at `b` and end at `e`. The condition `b < e` must hold; otherwise, a `std::invalid_argument` exception is thrown. **`Trading days` will be set as all days of the week** |
| interval(int trading_days, day_time b, day_time e) | Creates a time interval with start at `b` and end at `e` for the days given by the bitmask `trading_days`, the conditions `b < e` and $1 \le trading\_days \le 127$ must hold; otherwise, a `std::invalid_argument` exception is thrown |

#### Object `indicators::schedule` <Anchor :ids="['cpp-schedule']"/>

Constructors of `schedule`:

| Constructor                                | Description                                                                 |
|--------------------------------------------|-----------------------------------------------------------------------------|
| schedule()                                 | Creates an empty schedule.                                                  |
| schedule(const std::vector&lt;interval&gt;& sch)  | Creates a schedule initialized with a list of non-overlapping intervals. If intervals overlap, a `std::invalid_argument` exception is thrown. **The schedule intervals, when constructed, must either all contain `trading days` or all not contain `trading days`; otherwise, a `std::invalid_argument` exception is thrown** |
| schedule(const schedule& sch)              | Copy constructor.                                                           |

**Methods of `schedule`:**

| Method                         | Description                                                                 |
|--------------------------------|-----------------------------------------------------------------------------|
| bool empty() const | Checks whether the schedule is empty |
| bool is_in(const day_time& dt) const | Checks whether the specified time is within one of the schedule intervals (**returns `true` if the schedule is empty**) |
| bool is_in(int wd, const day_time& dt) const | Checks whether the specified time is within one of the schedule intervals for a given day of the week, $0 \le wd \le 6$ (**returns `true` if the schedule is empty**) |
| int trading_days() const | Returns the `trading days` of the schedule. **Returns `0` if the schedule intervals contained `trading days` in their constructors upon creation** |
| void set_trading_days(int trading_days) | Sets the `trading days` of all intervals; the value of this parameter must be an integer from the range `[1, 127]`, otherwise a `std::invalid_argument` exception is thrown. **The `trading days` can be set this way only if all schedule intervals did NOT contain `trading days` in their constructors upon creation** |

---

#### Constants

| Name        | Type | Value/Description                                                                 |
|-------------|------|-----------------------------------------------------------------------------------|
| WD_SUNDAY   | int  | `1 << 0`, Sunday.                                                                 |
| WD_MONDAY   | int  | `1 << 1`, Monday.                                                                 |
| WD_TUESDAY  | int  | `1 << 2`, Tuesday.                                                                |
| WD_WEDNESDAY| int  | `1 << 3`, Wednesday.                                                              |
| WD_THURSDAY | int  | `1 << 4`, Thursday.                                                               |
| WD_FRIDAY   | int  | `1 << 5`, Friday.                                                                 |
| WD_SATURDAY | int  | `1 << 6`, Saturday._                                                              |
| WHOLE_WEEK | int | `WD_SUNDAY | WD_MONDAY | WD_TUESDAY | WD_WEDNESDAY | WD_THURSDAY | WD_FRIDAY | WD_SATURDAY`, trade all week |
| WORK_WEEK | int | `WD_MONDAY | WD_TUESDAY | WD_WEDNESDAY | WD_THURSDAY | WD_FRIDAY`, trade Monday through Friday |

### Indicators

#### Simple Moving Average (`SMA`)

The formula is:

$$\mathit{SMA}_t = \frac{1}{n} \sum_{i=0}^{n - 1}p_{t-i}$$

where:  
- $\mathit{SMA}_t$ — SMA value at time $t$,  
- $p_{t-i}$ — source value (e.g., price) at time $t-i$,  
- $n$ — number of source values used for calculation (`SMA`).  

**Constructors of `SMA`:**

| Constructor                        | Description                                                                 |
|------------------------------------|-----------------------------------------------------------------------------|
| SMA()                              | Creates an object with an empty schedule. |
| SMA(const std::vector&lt;interval&gt;& sch) | Creates an object with a schedule.               |
| SMA(const schedule& sch)                  | Creates an object with a schedule.               |
| SMA(const std::string& key, bool load = true, bool save = ...) | Creates an object with an empty schedule, [the operating principle of `key`, `load`, `save` is described here](#shared-memory) |
| SMA(const std::vector&interval&gt;& sch, const std::string& key, bool load = true, bool save = ...) | Creates an object with a schedule, [the operating principle of `key`, `load`, `save` is described here](#shared-memory) |
| SMA(const schedule& sch, const std::string& key, bool load = true, bool save = ...) | Creates an object with a schedule, [the principle of `key`, `load`, `save` operation is described here](#shared-memory) |


**Methods of `SMA`:**

| Method                               | Description                                                                 |
|--------------------------------------|-----------------------------------------------------------------------------|
| size_t length() const                | Returns the number of elements used in calculation ($n$ in the formula).    |
| void set_length(size_t n)            | Sets the number of elements used in calculation. Must be an integer in `[1, 10000]` (default = 10). Otherwise throws `std::invalid_argument`. |
| size_t timeframe() const             | Returns the calculation timeframe, i.e., how often $p_{i}$ values are taken. |
| void set_timeframe(size_t timeframe) | Sets the calculation timeframe in seconds. Must be an integer in `[1, 86400]` (default = 1 second). Otherwise throws `std::invalid_argument`. Changing the timeframe clears the accumulated value queue. |
| int trading_days() const             | Returns the indicator’s `Trading days`.                                      |
| void set_trading_days(int td)        | Sets the indicator’s `Trading days`. Must be an integer in `[1, 127]`. Otherwise throws `std::invalid_argument`. |
| bool update(double p)                | Adds a new value $p_{i}$ for calculation. If the timeframe has elapsed, the value is added and the function returns `true`; otherwise `false`. |
| double value() const                 | Returns the current indicator value. Throws `std::out_of_range` if no elements are available. |
| void clear()                         | Clears the list of elements used for calculation.                           |
| bool empty()                         | Checks whether the list of elements is empty.                               |
| size_t size()                        | Returns the number of elements currently stored.                            |
| bool loaded() | Returns `true` if the data was loaded from `shared memory`, otherwise `false` |
| void shift(double p)                 | Adds the given value to all stored elements and recalculates the indicator. |

#### Exponential Moving Average (`EMA`)

The formula is:
$$\mathit{EMA}_t = \frac{2}{n + 1} (p_t - \mathit{EMA}_{t-1}) + \mathit{EMA}_{t-1}$$

where:  
- $\mathit{EMA}_t$ — EMA value at time $t$,  
- $\mathit{EMA}_{t-1}$ — EMA value at the previous time $t-1$,  
- $p_t$ — source value (e.g., price) at time $t$,  
- $n$ — number of source values used for calculation (`EMA`).  

**Constructors of `EMA`:**

| Constructor                        | Description                                                                 |
|------------------------------------|-----------------------------------------------------------------------------|
| EMA()                              | Creates an object with an empty schedule. |
| EMA(const std::vector&lt;interval&gt;& sch) | Creates an object with a schedule.               |
| EMA(const schedule& sch)                  | Creates an object with a schedule.               |
| EMA(const std::string& key, bool load = true, bool save = ...) | Creates an object with an empty schedule, [the operating principle of `key`, `load`, `save` is described here](#shared-memory) |
| EMA(const std::vector&interval&gt;& sch, const std::string& key, bool load = true, bool save = ...) | Creates an object with a schedule, [the operating principle of `key`, `load`, `save` is described here](#shared-memory) |
| EMA(const schedule& sch, const std::string& key, bool load = true, bool save = ...) | Creates an object with a schedule, [the principle of `key`, `load`, `save` operation is described here](#shared-memory) |


**Methods of `EMA`:**

| Method                               | Description                                                                 |
|--------------------------------------|-----------------------------------------------------------------------------|
| size_t length() const                | Returns the number of elements used in calculation ($n$ in the formula).    |
| void set_length(size_t n)            | Sets the number of elements used in calculation. Must be an integer in `[1, 10000]` (default = 10). Otherwise throws `std::invalid_argument`. |
| size_t timeframe() const             | Returns the calculation timeframe, i.e., how often $p_i$ values are taken.  |
| void set_timeframe(size_t timeframe) | Sets the calculation timeframe in seconds. Must be an integer in `[1, 86400]` (default = 1 second). Otherwise throws `std::invalid_argument`. Changing the timeframe clears the accumulated value queue. |
| int trading_days() const             | Returns the indicator’s `Trading days`.                                      |
| void set_trading_days(int td)        | Sets the indicator’s `Trading days`. Must be an integer in `[1, 127]`. Otherwise throws `std::invalid_argument`. |
| bool update(double p)                | Adds a new value $p_i$ for calculation. If the timeframe has elapsed, the value is added and the function returns `true`; otherwise `false`. |
| double value() const                 | Returns the current indicator value. Throws `std::out_of_range` if no elements are available. |
| void clear()                         | Clears the list of elements used for calculation.                           |
| bool empty()                         | Checks whether the list of elements is empty.                               |
| size_t size()                        | Returns the number of elements currently stored.                            |
| bool loaded() | Returns `true` if the data was loaded from `shared memory`, otherwise `false` |
| void shift(double p)                 | Adds the given value to all stored elements and recalculates the indicator. |

#### Maximum over Interval (`Max`)

The formula is:

$$\mathit{Max}_t = \max(p_{t}, p_{t-1}, ... , p_{t-n+1})$$

where:  
- $\mathit{Max}_t$ — value of the indicator at time $t$,  
- $p_t$ — source value (e.g., price) at time $t$,  
- $p_i$ — source value at time $i$,  
- $n$ — number of source values used for calculation (`Max`).  

**Constructors of `Max`:**

| Constructor                        | Description                                                                 |
|------------------------------------|-----------------------------------------------------------------------------|
| Max()                              | Creates an object with an empty schedule. |
| Max(const std::vector&lt;interval&gt;& sch) | Creates an object with a schedule.               |
| Max(const schedule& sch)                  | Creates an object with a schedule.               |
| Max(const std::string& key, bool load = true, bool save = ...) | Creates an object with an empty schedule, [the operating principle of `key`, `load`, `save` is described here](#shared-memory) |
| Max(const std::vector&interval&gt;& sch, const std::string& key, bool load = true, bool save = ...) | Creates an object with a schedule, [the operating principle of `key`, `load`, `save` is described here](#shared-memory) |
| Max(const schedule& sch, const std::string& key, bool load = true, bool save = ...) | Creates an object with a schedule, [the principle of `key`, `load`, `save` operation is described here](#shared-memory) |


**Methods of `Max`:**

| Method                               | Description                                                                 |
|--------------------------------------|-----------------------------------------------------------------------------|
| size_t length() const                | Returns the number of elements used in calculation ($n$ in the formula).    |
| void set_length(size_t n)            | Sets the number of elements used in calculation. Must be an integer in `[1, 10000]` (default = 10). Otherwise throws `std::invalid_argument`. |
| size_t timeframe() const             | Returns the calculation timeframe, i.e., how often $p_i$ values are taken.  |
| void set_timeframe(size_t timeframe) | Sets the calculation timeframe in seconds. Must be an integer in `[1, 86400]` (default = 1 second). Otherwise throws `std::invalid_argument`. Changing the timeframe clears the accumulated value queue. |
| int trading_days() const             | Returns the indicator’s `Trading days`.                                      |
| void set_trading_days(int td)        | Sets the indicator’s `Trading days`. Must be an integer in `[1, 127]`. Otherwise throws `std::invalid_argument`. |
| bool update(double p)                | Adds a new value $p_i$ for calculation. If the timeframe has elapsed, the value is added and the function returns `true`; otherwise `false`. |
| double value() const                 | Returns the current indicator value. Throws `std::out_of_range` if no elements are available. |
| void clear()                         | Clears the list of elements used for calculation.                           |
| bool empty()                         | Checks whether the list of elements is empty.                               |
| size_t size()                        | Returns the number of elements currently stored.                            |
| bool loaded() | Returns `true` if the data was loaded from `shared memory`, otherwise `false` |
| void shift(double p)                 | Adds the given value to all stored elements and recalculates the indicator. |

#### Minimum over Interval (`Min`)

The formula is:

$$\mathit{Min}_t = \min(p_{t}, p_{t-1}, ... , p_{t-n+1})$$

where:  
- $\mathit{Min}_t$ — value of the indicator at time $t$,  
- $p_t$ — source value (e.g., price) at time $t$,  
- $n$ — number of source values used for calculation (`Min`).  


**Constructors of `Min`:**

| Constructor                        | Description                                                                 |
|------------------------------------|-----------------------------------------------------------------------------|
| Min()                              | Creates an object with an empty schedule. |
| Min(const std::vector&lt;interval&gt;& sch) | Creates an object with a schedule.               |
| Min(const schedule& sch)                  | Creates an object with a schedule.               |
| Min(const std::string& key, bool load = true, bool save = ...) | Creates an object with an empty schedule, [the operating principle of `key`, `load`, `save` is described here](#shared-memory) |
| Min(const std::vector&interval&gt;& sch, const std::string& key, bool load = true, bool save = ...) | Creates an object with a schedule, [the operating principle of `key`, `load`, `save` is described here](#shared-memory) |
| Min(const schedule& sch, const std::string& key, bool load = true, bool save = ...) | Creates an object with a schedule, [the principle of `key`, `load`, `save` operation is described here](#shared-memory) |

**Methods of `Min`:**

| Method                               | Description                                                                 |
|--------------------------------------|-----------------------------------------------------------------------------|
| size_t length() const                | Returns the number of elements used in calculation ($n$ in the formula).    |
| void set_length(size_t n)            | Sets the number of elements used in calculation. Must be an integer in `[1, 10000]` (default = 10). Otherwise throws `std::invalid_argument`. |
| size_t timeframe() const             | Returns the calculation timeframe, i.e., how often $p_i$ values are taken.  |
| void set_timeframe(size_t timeframe) | Sets the calculation timeframe in seconds. Must be an integer in `[1, 86400]` (default = 1 second). Otherwise throws `std::invalid_argument`. Changing the timeframe clears the accumulated value queue. |
| int trading_days() const             | Returns the indicator’s `Trading days`.                                      |
| void set_trading_days(int td)        | Sets the indicator’s `Trading days`. Must be an integer in `[1, 127]`. Otherwise throws `std::invalid_argument`. |
| bool update(double p)                | Adds a new value $p_i$ for calculation. If the timeframe has elapsed, the value is added and the function returns `true`; otherwise `false`. |
| double value() const                 | Returns the current indicator value. Throws `std::out_of_range` if no elements are available. |
| void clear()                         | Clears the list of elements used for calculation.                           |
| bool empty()                         | Checks whether the list of elements is empty.                               |
| size_t size()                        | Returns the number of elements currently stored.                            |
| bool loaded() | Returns `true` if the data was loaded from `shared memory`, otherwise `false` |
| void shift(double p)                 | Adds the given value to all stored elements and recalculates the indicator. |

#### Variance (`Var`)

The formula is:

$$\mathit{Var}_t = \frac{1}{n}\sum_{i=0}^{n-1}{\left( p_{t - i} - \overline{p} \right) ^2}$$

where:  
- $\mathit{Var}_t$ — value of the indicator at time $t$,  
- $\overline{p} = \frac{1}{n}\sum_{i=0}^{n-1}{p_{t - i}}$ ,  
- $p_{t-i}$ — source value (e.g., price) at time $t-i$,  
- $n$ — number of source values used for calculation (`Var`).  

**Constructors of `Var`:**

| Constructor                        | Description                                                                 |
|------------------------------------|-----------------------------------------------------------------------------|
| Var()                              | Creates an object with an empty schedule. |
| Var(const std::vector&lt;interval&gt;& sch) | Creates an object with a schedule.               |
| Var(const schedule& sch)                  | Creates an object with a schedule.               |
| Var(const std::string& key, bool load = true, bool save = ...) | Creates an object with an empty schedule, [the operating principle of `key`, `load`, `save` is described here](#shared-memory) |
| Var(const std::vector&interval&gt;& sch, const std::string& key, bool load = true, bool save = ...) | Creates an object with a schedule, [the operating principle of `key`, `load`, `save` is described here](#shared-memory) |
| Var(const schedule& sch, const std::string& key, bool load = true, bool save = ...) | Creates an object with a schedule, [the principle of `key`, `load`, `save` operation is described here](#shared-memory) |


**Methods of `Var`:**

| Method                               | Description                                                                 |
|--------------------------------------|-----------------------------------------------------------------------------|
| size_t length() const                | Returns the number of elements used in calculation ($n$ in the formula).    |
| void set_length(size_t n)            | Sets the number of elements used in calculation. Must be an integer in `[1, 10000]` (default = 10). Otherwise throws `std::invalid_argument`. |
| size_t timeframe() const             | Returns the calculation timeframe, i.e., how often $p_i$ values are taken.  |
| void set_timeframe(size_t timeframe) | Sets the calculation timeframe in seconds. Must be an integer in `[1, 86400]` (default = 1 second). Otherwise throws `std::invalid_argument`. Changing the timeframe clears the accumulated value queue. |
| int trading_days() const             | Returns the indicator’s `Trading days`.                                      |
| void set_trading_days(int td)        | Sets the indicator’s `Trading days`. Must be an integer in `[1, 127]`. Otherwise throws `std::invalid_argument`. |
| bool update(double p)                | Adds a new value $p_i$ for calculation. If the timeframe has elapsed, the value is added and the function returns `true`; otherwise `false`. |
| double value() const                 | Returns the current indicator value. Throws `std::out_of_range` if no elements are available. |
| void clear()                         | Clears the list of elements used for calculation.                           |
| bool empty()                         | Checks whether the list of elements is empty.                               |
| size_t size()                        | Returns the number of elements currently stored.                            |
| bool loaded() | Returns `true` if the data was loaded from `shared memory`, otherwise `false` |
| void shift(double p)                 | Adds the given value to all stored elements and recalculates the indicator. |

#### Standard Deviation (`StdDev`)

The formula is:

$$\mathit{StdDev}_t = \sqrt{\frac{1}{n}\sum_{i=0}^{n-1}{\left( p_{t - i} - \overline{p} \right) ^2}}$$

where:  
- $\mathit{StdDev}_t$ — value of the indicator at time $t$,  
- $\overline{p} = \frac{1}{n}\sum_{i=0}^{n-1}{p_{t - i}}$ ,  
- $p_{t-i}$ — source value (e.g., price) at time $t-i$,  
- $n$ — number of source values used for calculation (`StdDev` ).  

**Constructors of `StdDev`:**

| Constructor                        | Description                                                                 |
|------------------------------------|-----------------------------------------------------------------------------|
| StdDev()                           | Creates an object with an empty schedule. |
| StdDev(const std::vector&lt;interval&gt;& sch) | Creates an object with a schedule.               |
| StdDev(const schedule& sch)               | Creates an object with a schedule.               |
| StdDev(const std::string& key, bool load = true, bool save = ...) | Creates an object with an empty schedule, [the operating principle of `key`, `load`, `save` is described here](#shared-memory) |
| StdDev(const std::vector&interval&gt;& sch, const std::string& key, bool load = true, bool save = ...) | Creates an object with a schedule, [the operating principle of `key`, `load`, `save` is described here](#shared-memory) |
| StdDev(const schedule& sch, const std::string& key, bool load = true, bool save = ...) | Creates an object with a schedule, [the principle of `key`, `load`, `save` operation is described here](#shared-memory) |


**Methods of `StdDev`:**

| Method                               | Description                                                                 |
|--------------------------------------|-----------------------------------------------------------------------------|
| size_t length() const                | Returns the number of elements used in calculation ($n$ in the formula).    |
| void set_length(size_t n)            | Sets the number of elements used in calculation. Must be an integer in `[1, 10000]` (default = 10). Otherwise throws `std::invalid_argument`. |
| size_t timeframe() const             | Returns the calculation timeframe, i.e., how often $p_i$ values are taken.  |
| void set_timeframe(size_t timeframe) | Sets the calculation timeframe in seconds. Must be an integer in `[1, 86400]` (default = 1 second). Otherwise throws `std::invalid_argument`. Changing the timeframe clears the accumulated value queue. |
| int trading_days() const             | Returns the indicator’s `Trading days`.                                      |
| void set_trading_days(int td)        | Sets the indicator’s `Trading days`. Must be an integer in `[1, 127]`. Otherwise throws `std::invalid_argument`. |
| bool update(double p)                | Adds a new value $p_i$ for calculation. If the timeframe has elapsed, the value is added and the function returns `true`; otherwise `false`. |
| double value() const                 | Returns the current indicator value. Throws `std::out_of_range` if no elements are available. |
| void clear()                         | Clears the list of elements used for calculation.                           |
| bool empty()                         | Checks whether the list of elements is empty.                               |
| size_t size()                        | Returns the number of elements currently stored.                            |
| bool loaded() | Returns `true` if the data was loaded from `shared memory`, otherwise `false` |
| void shift(double p)                 | Adds the given value to all stored elements and recalculates the indicator. |

#### Bollinger Bands (`BB`)

Bollinger Bands consist of three values, calculated as follows:

$$\mathit{ML}_t = \frac{1}{n} \sum_{i=0}^{n - 1}p_{t-i}$$

$$\mathit{TL}_t = \mathit{ML}_t + d \times \mathit{StdDev}_t$$

$$\mathit{BL}_t = \mathit{ML}_t - d \times \mathit{StdDev}_t$$

where:  
- $\mathit{ML}_t$, $\mathit{TL}_t$, $\mathit{BL}_t$ — middle, top, and bottom lines at time $t$,  
- $\mathit{StdDev}_t = \sqrt{\frac{1}{n}\sum_{i=0}^{n-1}{\left( p_{t - i} - \overline{p} \right) ^2}}$ ,  
- $\overline{p} = \frac{1}{n}\sum_{i=0}^{n-1}{p_{t - i}}$ ,  
- $p_{t-i}$ — source value (e.g., price) at time $t-i$,  
- $d$ — deviation multiplier,  
- $n$ — number of source values used for calculation (`BB`).  

---

**Constructors of `BB`:**

| Constructor                        | Description                                                                 |
|------------------------------------|-----------------------------------------------------------------------------|
| BB()                               | Creates an object with an empty schedule. |
| BB(const std::vector&lt;interval&gt;& sch) | Creates an object with a schedule.               |
| BB(const schedule& sch)                   | Creates an object with a schedule.               |
| BB(const std::string& key, bool load = true, bool save = ...) | Creates an object with an empty schedule, [the operating principle of `key`, `load`, `save` is described here](#shared-memory) |
| BB(const std::vector&interval&gt;& sch, const std::string& key, bool load = true, bool save = ...) | Creates an object with a schedule, [the operating principle of `key`, `load`, `save` is described here](#shared-memory) |
| BB(const schedule& sch, const std::string& key, bool load = true, bool save = ...) | Creates an object with a schedule, [the principle of `key`, `load`, `save` operation is described here](#shared-memory) |


**Methods of `BB`:**

| Method                               | Description                                                                 |
|--------------------------------------|-----------------------------------------------------------------------------|
| size_t length() const                | Returns the number of elements used in calculation ($n$ in the formula).    |
| void set_length(size_t n)            | Sets the number of elements used in calculation. Must be an integer in `[1, 10000]` (default = 10). Otherwise throws `std::invalid_argument`. |
| size_t timeframe() const             | Returns the calculation timeframe, i.e., how often $p_i$ values are taken.  |
| void set_timeframe(size_t timeframe) | Sets the calculation timeframe in seconds. Must be an integer in `[1, 86400]` (default = 1 second). Otherwise throws `std::invalid_argument`. Changing the timeframe clears the accumulated value queue. |
| double d() const                     | Returns the value of $d$.                                                   |
| void set_d(double d)                 | Sets the value of $d$. Must be a floating-point number in `[1, 1000]` (default = 4). Otherwise throws `std::invalid_argument`. |
| int trading_days() const             | Returns the indicator’s `Trading days`.                                      |
| void set_trading_days(int td)        | Sets the indicator’s `Trading days`. Must be an integer in `[1, 127]`. Otherwise throws `std::invalid_argument`. |
| bool update(double p)                | Adds a new value $p_i$ for calculation. If the timeframe has elapsed, the value is added and the function returns `true`; otherwise `false`. |
| double value() const                 | Returns the current ML value. Throws `std::out_of_range` if no elements are available. |
| double tl() const                    | Returns the current TL value. Throws `std::out_of_range` if no elements are available. |
| double ml() const                    | Returns the current ML value. Throws `std::out_of_range` if no elements are available. |
| double bl() const                    | Returns the current BL value. Throws `std::out_of_range` if no elements are available. |
| void clear()                         | Clears the list of elements used for calculation.                           |
| bool empty()                         | Checks whether the list of elements is empty.                               |
| size_t size()                        | Returns the number of elements currently stored.                            |
| bool loaded() | Returns `true` if the data was loaded from `shared memory`, otherwise `false` |
| void shift(double p)                 | Adds the given value to all stored elements and recalculates the indicator. |

#### Relative Strength Index (`RSI`) <Anchor :ids="['indicators-rsi']"/>

The formula is:

$$\mathit{RSI}_t = 100 - \frac{100}{1 + \mathit{RS}_t}$$

where:  
- $\mathit{RSI}_t$ — RSI value at time $t$,  

- $\mathit{RS}_t = \frac{EMA\_GAIN_t}{EMA\_LOSS_t}$,  

- $\mathit{EMA\_GAIN}_t = \frac{2}{n + 1} (G_t - \mathit{EMA\_GAIN}_{t-1}) + \mathit{EMA\_GAIN}_{t-1}$,  

- $\mathit{EMA\_LOSS}_t = \frac{2}{n + 1} (L_t - \mathit{EMA\_LOSS}_{t-1}) + \mathit{EMA\_LOSS}_{t-1}$,  

with:  

$G_{t} = \begin{cases} 
     p_t - p_{t-1}, &\text{if}\enspace p_t \ge p_{t-1}\\
     0, &\text{if}\enspace p_t < p_{t-1} 
   \end{cases}$;
   
   
$L_{t} = \begin{cases} 
     p_{t-1} - p_t, &\text{if}\enspace p_t \le p_{t-1}\\
     0, &\text{if}\enspace p_t > p_{t-1} 
   \end{cases}$;

$p_t$ — source value (e.g., price) at time $t$;

$n + 1$ — number of source values used for calculation (`RSI`).  

**Constructors of `RSI`:**

| Constructor                        | Description                                                                 |
|------------------------------------|-----------------------------------------------------------------------------|
| RSI()                              | Creates an object with an empty schedule. |
| RSI(const std::vector&lt;interval&gt;& sch) | Creates an object with a schedule.               |
| RSI(const schedule& sch)                  | Creates an object with a schedule.               |
| RSI(const std::string& key, bool load = true, bool save = ...) | Creates an object with an empty schedule, [the operating principle of `key`, `load`, `save` is described here](#shared-memory) |
| RSI(const std::vector&interval&gt;& sch, const std::string& key, bool load = true, bool save = ...) | Creates an object with a schedule, [the operating principle of `key`, `load`, `save` is described here](#shared-memory) |
| RSI(const schedule& sch, const std::string& key, bool load = true, bool save = ...) | Creates an object with a schedule, [the principle of `key`, `load`, `save` operation is described here](#shared-memory) |


**Methods of `RSI`:**

| Method                               | Description                                                                 |
|--------------------------------------|-----------------------------------------------------------------------------|
| size_t length() const                | Returns the number of elements used in calculation ($n$ in the formula).    |
| void set_length(size_t n)            | Sets the number of elements used in calculation. Must be an integer in `[1, 10000]` (default = 10). Otherwise throws `std::invalid_argument`. |
| size_t timeframe() const             | Returns the calculation timeframe, i.e., how often $p_i$ values are taken.  |
| void set_timeframe(size_t timeframe) | Sets the calculation timeframe in seconds. Must be an integer in `[1, 86400]` (default = 1 second). Otherwise throws `std::invalid_argument`. Changing the timeframe clears the accumulated value queue. |
| int trading_days() const             | Returns the indicator’s `Trading days`.                                      |
| void set_trading_days(int td)        | Sets the indicator’s `Trading days`. Must be an integer in `[1, 127]`. Otherwise throws `std::invalid_argument`. |
| bool update(double p)                | Adds a new value $p_i$ for calculation. If the timeframe has elapsed, the value is added and the function returns `true`; otherwise `false`. |
| double value() const                 | Returns the current indicator value. Throws `std::out_of_range` if no elements are available. |
| void clear()                         | Clears the list of elements used for calculation.                           |
| bool empty()                         | Checks whether the list of elements is empty.                               |
| size_t size()                        | Returns the number of elements currently stored.                            |
| bool loaded() | Returns `true` if the data was loaded from `shared memory`, otherwise `false` |
| void shift(double p)                 | Adds the given value to all stored elements and recalculates the indicator. |

### Collections

#### Ring Buffer-Based Deque (`ring_deque`) <Anchor :ids="['ring-deque']"/>

A deque (double-ended queue) that stores data in a ring buffer, which in turn is placed in `shared memory`. Since the data is stored in `shared memory`, the following restrictions apply to the data type:
1. The type must be trivially copyable;
2. The type must be standard-layout;
3. The type cannot be a pointer or smart pointer; if it is a struct, its fields also cannot be pointers or smart pointers.

A buffer of size `161 600` bytes is always allocated for the data, so the maximum number of elements that can be placed in the deque depends on the element size.

**Constructors of `ring_deque`:**

| Constructor                                         | Description                                                                  |
|-----------------------------------------------------|------------------------------------------------------------------------------|
| ring_deque&lt;T&gt;(const std::string& key, bool load = true, bool save = ...) | Create an object storing objects of type `T`, [the principle of `key`, `load`, `save` is described here](#shared-memory) |


**Methods of `ring_deque`:**

| Method                                        | Description                                                                  |
|----------------------------------------------|------------------------------------------------------------------------------|
| bool empty() const | Check whether the collection is empty |
| size_t size() const | Get the current number of elements in the collection |
| size_t max_capacity() const | Get the maximum number of elements that can be placed in the collection |
| void clear() | Clear the collection |
| void push_back(const T& v) | Add an element to the end of the collection, after the current last element. If there is no space to add, throws `std::overflow_error` |
| void push_front(const T& v) | Add an element to the beginning of the collection, before the current first element. If there is no space to add, throws `std::overflow_error` |
| void pop_back() | Remove the current last element of the collection. If the collection is empty, throws `std::underflow_error` |
| void pop_front() | Remove the current first element of the collection. If the collection is empty, throws `std::underflow_error` |
| const T& back() const | Get a const reference to the current last element of the collection. If the collection is empty, throws `std::underflow_error` |
| T& back() | Get a reference to the current last element of the collection. If the collection is empty, throws `std::underflow_error` |
| const T& front() const | Get a const reference to the current first element of the collection. If the collection is empty, throws `std::underflow_error` |
| T& front() | Get a reference to the current first element of the collection. If the collection is empty, throws `std::underflow_error` |
| const T& operator[](size_t i) const | Get a const reference to the `i`-th element of the collection. If `i` is less than zero or greater than `size()`, throws `std::out_of_range` |
| T& operator[](size_t i) | Get a reference to the `i`-th element of the collection. If `i` is less than zero or greater than `size()`, throws `std::out_of_range` |

## Examples of Accessing Portfolio, Instrument, Trade, and Position Parameters

Suppose there is a portfolio named "si", and it contains one financial instrument — the dollar futures "SiH6". To get, for example, the bid price and bid volume of the portfolio's financial instrument and store these values in variables, you need to write the following code:

```C
security s = get_security();
double bid = s.bid();
long long amount_bid = s.amount_bid();
```

___

To get, for example, the portfolio position and buy signal, you need to write:

```C
portfolio p = get_portfolio();
double lim_buy = p.lim_b();
long long pos = p.pos();
```

___

<Anchor :ids="['__sec_status_check__']"/>To check, for example, whether orders can currently be placed for the instrument and whether the robot has an active connection receiving order books:

```C
security s = get_security();
if ((s.trading_status() & TRADING_CAN_PLACE) && (s.conn_online() & MARKET_DATA_OB_ONLINE))
{
    // TODO place your code here
}
```

___

The portfolio position can be calculated manually by dividing the main financial instrument's position by its weight in the portfolio, like this:

```C
security_fields sf = get_security_fields();
long long pos = sf.pos() / sf.count();
```

___

To calculate the spread for portfolio trades, you can use the formula:

```C
portfolio p = get_portfolio();
return p.deal("SiH6").price;
```

___

You can save and load a value from "data" as follows:

```C
portfolio p = get_portfolio("si");
p.data()["key"] = 10;
double p = p.data()["key"];
```

___

<Anchor hide :ids="['__Example1__']"/>To get, for example, the last trade price for a financial instrument from the SPB exchange (retrieving the last trade price by key is only available for the SPB exchange):

```C
security s = get_security("SPB_AGGR_AAPL");
const spb_commons& c = s.spb_common();
double p = c.price_last;
```

___

<Anchor hide :ids="['__Example2__']"/>To, for example, set and then get the value of "user field #0"

```C
portfolio p = get_portfolio();
p.set_uf0(user_value(123));
const user_value& v = p.uf0();
return v.value();
```

___

<Anchor hide :ids="['__Example8__']"/>To calculate, for example, the weighted average bid over the first 10 order book entries (strongly NOT recommended to iterate over the entire order book, as it changes frequently and your code will run slowly):

```C
double sum1 = 0, sum2 = 0, avg_bid = 0;
security s = get_security("SPB_AGGR_AAPL");
order_book ob = s.orderbook();
if (ob.is_available())
{
    int i = 0;
    while (i <= 10 && ob.has_next_bid())
    {
        i++;
        std::pair<double, long long> b = ob.next_bid();
        sum1 += b.first * b.second;
        sum2 += b.second;
    }
}
avg_bid = (sum2 != 0) ? (sum1 / sum2) : 0;
```

___

<Anchor hide :ids="['__Example3__']"/>To loop through all financial instruments in the portfolio and output their names to the log:

```C
portfolio p = get_portfolio();
p.restart_sec_iter();
while (p.has_next_sec())
{
    security_fields sf = p.next_sec();
    log_info(sf.sec_key());
}
```

___

<Anchor hide :ids="['__Example9__']"/>To calculate, for example, the total volume of active portfolio orders for a financial instrument at a given price of 100:

```C
security_fields sf = get_security_fields();
order_pool p = sf.orders();
long long amount = 0;
while (p.has_next())
{
    order_item o = p.next();
    if (o.status == RUNNING && fabs(o.price - 100) < 1e-9)
    {
        amount += o.amount_rest;
    }
}
```

___

To find, for example, the current position in a financial instrument and the current balance in a currency:

```C
connection c = get_connection("okex_send_test");
coin_item ci = c.coin("BTC");
sec_item si = c.sec("isolated/BTC-USD-SWAP");
double coin_pos = ci.pos();
long long sec_pos = si.pos();
```

___

## Examples of Using Functions and Classes

Suppose there is a portfolio named "test" containing two financial instruments: the RTS index futures "RIH6" and its call option with a strike price of 70000 "RI70000BB6". The position in both instruments is 1, and the trading direction for both is [On buy](params-description.md#s.on_buy) = `Buy`.

Let's calculate the delta of one of the portfolio instruments, for example, "RIH6". To do this, we will use the delta function from the options module. The delta of a futures contract is always 1. To verify this, write the following code:

```C
return S_delta("RIH6");
```

and execute this code, we will get 1 as a result. If we want to calculate delta with a refinancing rate, we can specify the optional parameter rate, for example, set it to 6.25%:

```C
return P_delta("test");
```

here "test" is the portfolio name (for portfolios with other names, you should use their respective names). The portfolio's delta will be equal to the sum of the deltas of its instruments, taking into account position size and trading direction:

$$\Delta_{portfolio}=\sum_{i\in portfolio}\Delta_i \times pos_i \times 
    \begin{cases}
      1, &\text{if}\enspace On\enspace buy_i=Buy\\
     -1, &\text{if}\enspace On\enspace buy_i=Sell 
    \end{cases}$$  

where $i$ is the `i`-th instrument in the portfolio, $\Delta_i$ is the delta of the `i`-th portfolio instrument, $pos_i$ is the position of the `i`-th portfolio instrument, and $On\enspace buy_i$ is the [On buy](params-description.md#s.on_buy) setting of the `i`-th portfolio instrument. The portfolio values for gamma, vega, theta, and implied volatility are calculated similarly. Functions for their calculation are called in the same way as the delta example. The price function is also called similarly to delta, but it cannot be called for a portfolio — it is available only for individual financial instruments.

___

Now let's consider an example of using functions that allow more "flexible" calculation of required values, as they accept a broader set of input arguments. However, these functions work exclusively with options, and when using them, you must clearly know whether you are calculating a call or a put option. For example, let's calculate the implied volatility of the option "RI70000BB6", using the best bid prices for both the option and the underlying asset:

```C
security s1 = get_security("RIH6");
security s2 = get_security("RI70000BB6");
return CIV(s1.bid(), s2.strike(), s2.exp_date(), s2.bid());
```

___

<Anchor hide :ids="['__Example4__']"/>To check if the current time is before noon:

```C
day_time t = get_day_time();
day_time t1(12, 0, 0);
return t < t1;
```

___

<Anchor hide :ids="['__Example7__']"/>Example of a timer every 10 seconds:

```C
static timers::timer t(10000000000LL);
if (t.tick())
{
    // do some operation
}
```

___

Example of performing an operation daily, not earlier than 10:00:

```C
static timers::day_timer t(10, 0);
if (t.tick())
{
    // do some operation
}
```

___

Example of accessing and modifying "user fields" (increase the value of the `i`-th field by `i`):<Anchor hide :ids="['__Example6__']"/>

```C
portfolio p = get_portfolio();
for (int i = 0; i < 20; i++)
{
    double v = std::invoke(uf[i], p).value();// get value
    std::invoke(set_uf[i], p, user_value(v + i));// set value
}
return 0;
```

___

## Examples of Writing Ratio Buy/Sell Formulas

When writing formulas, you can use any financial instruments that are part of any portfolio. You can also access values from other portfolios, for example their instrument positions.

To use the [Ratio sell/buy formula](params-description.md#s.ratio_b_formula) field, you must first set the [Ratio type](params-description.md#s.ratio_type) parameter for the selected portfolio instrument to `Ratio formula`. After that, press Enter, apply the changes by clicking the Apply button, and go to the Formulas tab to write the necessary code.

Suppose there is a portfolio named "si" containing one instrument — the dollar futures "SiH6", and the trading direction for this instrument is [On buy](params-description.md#s.on_buy) = `Buy`.

If [Ratio sign](params-description.md#s.ratio_sign) = "×", then the formula can only define a multiplier (used for both buy and sell). You can then enter a custom multiplier value for each side of the trade (for buy [Ratio buy formula](params-description.md#s.ratio_b_formula) and sell [Ratio sell formula](params-description.md#s.ratio_s_formula) scenarios separately), for example:

```C
security s = get_security("SiH6");
return sqrt(s.bid());
```

In this case, the same multiplier will be used to calculate [Buy](params-description.md#p.buy) and [Sell](params-description.md#p.sell), but if you want to use different multipliers, you need to enter different values ​​in [Ratio buy formula](params-description.md#s.ratio_b_formula) and [Ratio sell formula](params-description.md#s.ratio_s_formula), for example, like this:

```C
security s = get_security("SiH6");
return sqrt(s.bid());
```

```C
security s = get_security("SiH6");
return sqrt(s.offer());
```

for buy and sell, respectively.

In this case, when calculating [Buy](params-description.md#p.buy) the square root of the bid will be used, and when calculating [Sell](params-description.md#p.sell) the square root of the ask will be used.

If [Ratio sign](params-description.md#s.ratio_sign) = "+",  you can completely redefine the calculation formula for [Buy](params-description.md#p.buy) and [Sell](params-description.md#p.sell), To do this, first subtract the values currently in use, thereby zeroing out [Buy](params-description.md#p.buy) and [Sell](params-description.md#p.sell):

```C
security s = get_security("SiH6");
return -s.bid();
```

```C
security s = get_security("SiH6");
return -s.offer();
```

for buy and sell, respectively, and then add a new value to [Buy](params-description.md#p.buy) and [Sell](params-description.md#p.sell), for example like this:

```C
security s = get_security("SiH6");
double price = s.offer() * 3 + 5;
return -s.offer() + price;
```

and

```C
security s = get_security("SiH6");
double price = s.bid() * 3 + 5;
return -s.bid() + price;
```

Now the value of the `price` variable will serve as the new values for [Buy](params-description.md#p.buy) and [Sell](params-description.md#p.sell) when calculating each parameter.  It should be noted that without using `Ratio formula` such a "sophisticated" value would not have been possible to achieve.
___

Let's consider another example. Suppose there is a portfolio named "test" containing two instruments:
- USD futures "SiH6" with [On buy](params-description.md#s.on_buy) = `Buy`, and it is marked as [Is first](params-description.md#s.is_first);
- RTS index futures "RIH6" with [On buy](params-description.md#s.on_buy) = `Buy` (for this example, the [Is first](params-description.md#s.is_first) flag of the non-primary instrument is irrelevant).

To use these two instruments in one portfolio, their prices in points must be expressed in the same unit. USD trades in RUB (`1 pt = 1 rub`), while the RTS index does not. For the index, `1 pt = 0.02 * $price rub` (where `$price` is the USD/RUB rate; it is dynamic, not a constant).

There are two equivalent solutions, both implemented via `Ratio formula` and producing identical results:

1. For USD, set [Ratio](params-description.md#s.ratio) = `1`.  
   For the RTS index, choose [Ratio sign](params-description.md#s.ratio_sign) = "×" and write the following in [Ratio buy formula](params-description.md#s.ratio_b_formula):


    ```C
    security s = get_security("SiH6");
    return (0.02 * s.offer() * 0.001);
    ```

    in `Ratio sell formula` write the following:

    ```C
    security s = get_security("SiH6");
    return (0.02 * s.bid() * 0.001);
    ```

    Thus, when calculating [Buy](params-description.md#p.buy)  we will use the dollar's ask price, and when calculating [Sell](params-description.md#p.sell) -  its bid price, resulting in a value expressed in rubles.

2. For the dollar, simply set [Ratio](params-description.md#s.ratio) = 1. For the RTS index, select [Ratio sign](params-description.md#s.ratio_sign) = "+", and in [Ratio buy formula](params-description.md#s.ratio_b_formula) enter the following (first zero out the value, as in the previous example, then set a new one):

    ```C
    security s1 = get_security("SiH6");
    security s2 = get_security("RIH6");
    double price = s2.offer() * 0.02 * s1.offer() * 0.001;
    return -s2.offer() + price;
    ```

    in [Ratio sell formula](params-description.md#s.ratio_s_formula) write the following:

    ```C
    security s1 = get_security("SiH6");
    security s2 = get_security("RIH6");
    double price = s2.bid() * 0.02 * s1.bid() * 0.001;
    return -s2.bid() + price;
    ```

    Now the value of the "price" variable will serve as the new values (so to speak, from the RTS index side) used to calculate [Buy](params-description.md#p.buy) and [Sell](params-description.md#p.sell), respectively.

<Anchor hide :ids="['__Example5__']"/>
## Examples of Using Indicators

The simplest example of calculating `SMA` without any additional settings (i.e., a 1-second timeframe and 10 values for averaging):
```C
security s = get_security();// get main security
static indicators::SMA sma;// initialize SMA object as static variable
sma.update(s.mid_price());// try to update SMA value, by adding new price
return sma.value();// get current SMA value
```
---

Example of calculating `EMA` using a schedule (`Trading days` by default are all seven days of the week, 1-second timeframe and 10 values for averaging):
```C
security s = get_security();// get main security
static indicators::EMA ema({{{7, 0}, {18, 45}}, {{19, 0}, {23, 50}}});// initialize EMA with trading schedule: 7:00-18:45, 19:00-23:50
ema.update(s.mid_price());// try to update EMA value, by adding new price
return ema.value();// get current EMA value
```
---

Example of setting different schedules for different days of the week:
```
static indicators::EMA ema({{WHOLE_WEEK, {7, 0}, {18, 45}}, {WORK_WEEK, {19, 0}, {23, 50}}});// initialize EMA with trading schedule: 7:00-18:45 for whole week, 19:00-23:50 only for Monday, Tuesday, Wednesday, Thursday, Friday
```
---

Example of calculating `Var` using user field values to configure indicator parameters and handling missing prices for a given financial instrument:
```C
portfolio p = get_portfolio();// get current portfolio
user_value td = p.uf0();// get Trading days value from user field 0
user_value len = p.uf1();// get length value from user field 1
user_value tf = p.uf2();// get timeframe value from user field 2
security s = get_security();// get main security

static indicators::Var v({{{7, 0}, {23, 0}}});// initialize Var with trading schedule: 7:00-23:00
v.set_timeframe(tf.value());// set timeframe value from user field 2
v.set_length(len.value());// set length value from user field 1
v.set_trading_days(td.value());// set Trading days value from user field 0

try// try to catch exception
{
    v.update(s.mid_price());// try to update Var value, by adding new price
}
catch(std::range_error& e)// if there is no mid_price value simply return -1
{
    return -1;
}
return v.value();// get current Var value
```
---
Examples of Setting `Trading days` for an Indicator:
```C
sma.set_trading_days(WD_MONDAY | WD_TUESDAY);// compute indicator value on Monday and Tuesday only
sma.set_trading_days(WORK_WEEK);// compute indicator value from Monday till Friday
sma.set_trading_days(WHOLE_WEEK & (~ WD_MONDAY));// compute indicator value from Tuesday till Sunday
```

<Anchor hide :ids="['__ExampleInd__']"/>
## Examples of Working with Indicators and Collections Placed in `shared memory`

Create an indicator in `shared memory`, loading data from `shared memory`:
```C
security s = get_security();// get main security
static indicators::SMA sma("qwe", true, true);// initialize SMA object as static variable
sma.set_length(1000);
sma.update(s.mid_price());// try to update SMA value, by adding new price
return sma.value();// get current SMA value
```

Output the list of current robot indicators placed in `shared memory` to the log:
```C
std::vector<indicators::indicator_info> vii = indicators::get_indicators();
for (auto& ii: vii)
{
    log_show(ii.to_str());
}
```

Output information about a given indicator stored in `shared memory` to the log:
```C
log_show(indicators::get_indicator("okex", "SMA", "qwe").second.to_str());
```

---

Delete a specific indicator placed in `shared memory`:
```C
return indicators::del_indicator("okex", "SMA", "qwe");
```

---
Create a deque ([`ring_deque`](c-api.html#ring-deque)) in `shared memory`, loading data from `shared memory`, using a given struct as the deque element:
```C
struct point
{
  int x = 0;
  int y = 0;
};

static indicators::ring_deque<point> v("vec", true, true);
v.push_back(point());

return v[0].x;

```

Delete a specific collection placed in `shared memory`:
```C
return indicators::del_indicator("okex", "rq8", "vec");
```

<Anchor hide :ids="['__shift_formula__']"/>
## [Shift formula](params-description.md#p.shift_formula) examples

[Shift mode](params-description.md#p.shift_mode) equal to `Standard`

```cpp
portfolio p = get_portfolio();
security_fields sf1 = get_security_fields();

deal_item d = p.deal();
if (!d.amount) return 0;

long long sf1_pos = sf1.pos();

long long q0_buy = (sf1_pos >= 0) ? (p.v_side() == 0 ? p.v_in_l(): p.v_in_r()) : (p.v_side() == 0 ? p.v_out_l(): p.v_out_r());
long long q0_sell = (sf1_pos <= 0) ? (p.v_side() == 0 ? p.v_in_l(): p.v_in_r()) : (p.v_side() == 0 ? p.v_out_l(): p.v_out_r());

double v = ((d.dir == BUY) ? q0_buy : q0_sell) * sf1.count();
if (!v) return 0;

double mult = d.amount / v;

if (d.dir == SELL)
{
    if (p.pos())
    {
        double k3 = (std::abs(p.lim_s() - p.lim_b()) - p.tp() - p.k()) * v / static_cast<double>(sf1_pos);
        double k4 = (p.lim_s() - p.lim_b() >= 0) ? (k3 + p.k2()) : (-k3 + p.k2());
        
        p.set_lim_b(p.lim_b() + mult * ((sf1_pos > 0) ? k4 : p.k1()));
        p.set_lim_s(p.lim_s() + mult * ((sf1_pos > 0) ? p.k2() : p.k()));
    }
    else
    {
        p.set_lim_b(p.lim_s() - p.tp());
        p.set_lim_s(p.lim_s() + mult * p.k());
    }
}
else
{
    if (p.pos())
    {   
        double k3 = (std::abs(p.lim_s() - p.lim_b()) - p.tp() - p.k()) * v / static_cast<double>(sf1_pos);
        double k4 = (p.lim_s() - p.lim_b() >= 0) ? (-k3 + p.k2()) : (k3 + p.k2());
        
        p.set_lim_s(p.lim_s() - mult * ((sf1_pos < 0) ? k4 : p.k1()));
        p.set_lim_b(p.lim_b() - mult * ((sf1_pos < 0) ? p.k2() : p.k()));
    }
    else
    {
        p.set_lim_s(p.lim_b() + p.tp());
        p.set_lim_b(p.lim_b() - mult * p.k());
    }
}
```

[Shift mode](params-description.md#p.shift_mode) equal to `Standard + X`

```cpp
portfolio p = get_portfolio();
security_fields sf1 = get_security_fields();

deal_item d = p.deal();
if (!d.amount) return 0;

long long sf1_pos = sf1.pos();

long long q0_buy = (sf1_pos >= 0) ? (p.v_side() == 0 ? p.v_in_l(): p.v_in_r()) : (p.v_side() == 0 ? p.v_out_l(): p.v_out_r());
long long q0_sell = (sf1_pos <= 0) ? (p.v_side() == 0 ? p.v_in_l(): p.v_in_r()) : (p.v_side() == 0 ? p.v_out_l(): p.v_out_r());

double v = ((d.dir == BUY) ? q0_buy : q0_sell) * sf1.count();
if (!v) return 0;

double mult = d.amount / v;

if (d.dir == SELL)
{
    p.set_lim_b(p.lim_b() + mult * ((sf1_pos > 0) ? p.x() : p.k1()));
    p.set_lim_s(p.lim_s() + mult * ((sf1_pos > 0) ? p.k2() : p.k()));
}
else
{
    p.set_lim_s(p.lim_s() - mult * ((sf1_pos < 0) ? p.x() : p.k1()));
    p.set_lim_b(p.lim_b() - mult * ((sf1_pos < 0) ? p.k2() : p.k()));
}
```

## Most Common Errors in Formulas Leading to Robot Crash <Anchor :ids="['errors']"/>

Since formulas are written in the unsafe programming language C++, runtime errors in formulas can lead to a crash of the entire robot. The most common types of such errors include:
- Integer division by zero (using data types like `int` and its variations);
- Accessing non-existent elements in a collection (e.g., calling `back()`on an empty container);
- Ignoring the domain of mathematical functions (e.g., taking the logarithm of a negative number or zero);
- Exhausting allocated memory due to uncontrolled accumulation of data in collections without proper cleanup.
