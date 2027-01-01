# Third-party notices

## AOSP DeskClock timer sound

The default alarm sound in `android/app/src/main/res/raw/timer_event.ogg` is derived from `res/raw/timer_expire.ogg` from the [Android Open Source Project DeskClock app](https://android.googlesource.com/platform/packages/apps/DeskClock/).

It is used under the [Apache License, Version 2.0](https://www.apache.org/licenses/LICENSE-2.0).

## TinyASR / tinyasr

[TinyASR](https://github.com/dkaraush/tinyasr) by Dmytro Karaush and Telegram, used under the [Apache License, Version 2.0](https://www.apache.org/licenses/LICENSE-2.0).

## TinyASRAndroid

[TinyASRAndroid](https://github.com/cayde-6/TinyASRAndroid) v0.3.0 by Maxim Egorov, used under the [Apache License, Version 2.0](https://www.apache.org/licenses/LICENSE-2.0). The vendored AAR (`android/app/libs/tinyasr-0.3.0.aar`) embeds its license and Rust third-party notices under `META-INF/tinyasr/`. Its NOTICE reads:

> TinyASRAndroid
> Copyright 2026 Maxim Egorov
>
> This independent project is not affiliated with Telegram. It wraps TinyASR
> by Dmitro Karaush / Telegram, https://github.com/dkaraush/tinyasr
> at revision c2e03f26442ab2e4b9e14c3919a85eede2f86d84 (Apache-2.0).
> This distribution patches TinyASR to expose explicit context phrases through its C API.
>
> The model weights are downloaded separately from
> https://huggingface.co/TelegramMessenger/TinyASR (Apache-2.0).
> Silero VAD: https://github.com/snakers4/silero-vad (MIT).
> Rust standard library notices: ThirdParty/Rust.

## TinyASR model and Silero VAD

The bundled `en-es-it-pt` model (`android/app/src/main/assets/tinyasr/en-es-it-pt.tzf`) is from [TelegramMessenger/TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) at pinned revision `0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239`, used under the [Apache License, Version 2.0](https://www.apache.org/licenses/LICENSE-2.0).

The bundled Silero VAD (`android/app/src/main/assets/tinyasr/silero_vad.onnx`) is from [Silero VAD](https://github.com/snakers4/silero-vad), used under the [MIT License](https://opensource.org/licenses/MIT).
