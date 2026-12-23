# XauTrendBot

Expert Advisor MT5 yang auto buy, sell dan close untuk XAUUSD.

> **Belum terbukti untung.** Logik diuji dengan harga rekaan sahaja, belum dengan
> data emas sebenar. Backtest dan guna akaun demo dahulu. Trading emas dengan
> leverage boleh menghabiskan modal.

## Cara ia trade

| Langkah | Peraturan |
|---|---|
| Buy | EMA50 atas EMA200 (H1), harga atas EMA200 (H4), ADX sekurang-kurangnya 20, candle H1 tutup atas high 20 candle sebelumnya |
| Sell | Terbalik daripada buy |
| Stop loss | 2 x ATR, dihantar sekali dengan order |
| Kunci profit | Bila untung 1.5 x ATR, SL ikut harga pada jarak 1 x ATR |
| Take profit | 4 x ATR |
| Jumaat | Close semua jam 21:00 waktu server |

Nak close terus bila untung cecah jumlah tertentu? Set `InpCloseProfit`, contohnya
`20` untuk 20 dalam mata wang akaun. Win rate biasanya naik, tetapi satu stop loss
boleh menelan banyak profit kecil. Bandingkan kedua-duanya dalam backtest.

## Had keselamatan

- Risiko 0.5% equity setiap trade, satu position sahaja, tiada martingale atau grid.
- Rugi 2% sehari: close dan berhenti sampai esok.
- Drawdown 10% dari puncak: close dan berhenti terus. Untuk reset: buang EA dari
  chart, tekan F3 dalam MT5, padam semua entri `XTB_...`, kemudian pasang semula.
  Pengeluaran duit juga dikira sebagai drawdown, jadi reset selepas withdraw.
- Akaun real ditolak selagi `InpAllowReal` = false.
- Gap harga dan slippage boleh menyebabkan rugi melebihi had ini.

**Modal kecil:** jika lot minimum melebihi had risiko, bot skip trade itu dan
menulis sebabnya dalam tab Experts. Dengan kontrak 100 oz, 0.01 lot dan SL sejauh
USD30 merisikokan USD30, jadi pada 0.5% ia perlukan equity kira-kira USD6,000.
Akaun cent atau risiko lebih tinggi ialah pilihan, tetapi risiko tinggi
mempercepat kerugian.

## Pasang

1. MT5: File > Open Data Folder > `MQL5/Experts`, letak `XauTrendBot.mq5`.
2. Buka dalam MetaEditor, tekan F7. Mesti 0 errors.
3. Backtest: View > Strategy Tester, pilih XAUUSD, H1, "Every tick based on real
   ticks", sekurang-kurangnya 3 tahun.
4. Uji pada tempoh yang tidak digunakan semasa mengubah setting.
5. Pasang pada chart XAUUSD akaun demo, hidupkan Algo Trading, biar 1-3 bulan.

MT5 mesti sentiasa terbuka. Guna VPS untuk jalan 24 jam. Bot tidak menapis berita
(NFP, CPI, FOMC), jadi matikan secara manual jika perlu.

## Apa yang perlu dilihat dalam backtest

Profit factor atas 1.2, sekurang-kurangnya 200 trade, drawdown yang anda sanggup
terima, dan masih untung bila spread dinaikkan. Kalau gagal, jangan guna duit
sebenar. ML hanya berbaloi ditambah selepas strategi asas lulus.
