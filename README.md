# 年賀状 宛名印刷 (AtenaPrinter)

A native SwiftUI app for macOS that prints the address side (あて名面) of Japanese postcards, with an emphasis on clean **連名** layout.
Inspired by [mcre/address-printing-on-jp-postcards](https://github.com/mcre/address-printing-on-jp-postcards).

![宛先](screenshots/1-recipients.png)

## 特徴
- **連名**: the surname is printed once and every given name starts at the same height. Every 様 lines up on one row. Choose between 頭揃え and 均等割付, and between top or centre for one-character names. With more people the font shrinks so the names stay clear of the address and sender areas
- **縦書き**: numbers become kanji (1→一), hyphens become a vertical ー, and small kana and punctuation are adjusted for vertical writing
- **Three steps**: ① 宛先 → ② 差出人 → ③ 印刷
- **宛先**: import from the Mac Contacts app (spouse and children from 関係 become 連名), or from CSV. Per-address 「今年は送る」 and 「喪中」 switches. Warnings for missing information
- **差出人**: as many sender patterns as you like (家族 / 自分だけ / 実家 …), each recipient can pick one, and the default applies otherwise
- **印刷**: a guided test print → position offset → final print. PDF output with one vector page per card at 100×148mm (handy for convenience-store printing)

## ビルド
Works with the Command Line Tools alone; Xcode isn't required.
```
./build.sh
open build/AtenaPrinter.app
```
In the print dialog, choose paper size 「はがき」 and scale 100%.

## CSV
`郵便番号,住所1,住所2,姓,名,連名1,連名2,…,敬称` (UTF-8 or Shift_JIS). See `sample.csv`.
