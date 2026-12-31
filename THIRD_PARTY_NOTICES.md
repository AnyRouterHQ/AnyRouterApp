# Third-party notices

## MarkdownUI

Markdown rendering uses swift-markdown-ui (https://github.com/gonzalezreal/swift-markdown-ui), licensed under the MIT License. Copyright (c) 2020 Guillermo Gonzalez.

## SwiftMath

Formulas in the Paper app are typeset by SwiftMath (https://github.com/mgriebling/SwiftMath), MIT License, Copyright (c) 2023 Computer Inspirations. It is a Swift port of iosMath (https://github.com/kostub/iosMath), MIT License, Copyright (c) 2013 MathChat. Its math fonts are under the SIL Open Font License or the GUST Font License; each font's license is in the package's `mathFonts.bundle`.

## llama.cpp

The GGUF engine links the official llama.cpp xcframework (https://github.com/ggml-org/llama.cpp), MIT License, Copyright (c) 2023-2026 The ggml authors.

## Test fixture

`Tests/Engines/Local/Fixtures/stories260K.gguf` is the 260K-parameter TinyStories model from https://huggingface.co/ggml-org/tiny-llamas (Andrej Karpathy's llama2.c, MIT License). It is used only to smoke-test the llama.cpp integration.

`Tests/Engines/Local/Fixtures/qwen3-chat-template.txt` is the chat template of Qwen/Qwen3-0.6B (https://huggingface.co/Qwen/Qwen3-0.6B), Apache License 2.0, used only to test that chat history renders as an append-only prefix. `Tests/Engines/Local/Fixtures/qwen3_5-chat-template.txt` is the chat template of the Qwen3.5 0.8B GGUF (Qwen team, Apache License 2.0), used for the same test. `Tests/Engines/Local/Fixtures/lfm3-chat-template.txt` is a short template written for this repository in the chat format of LiquidAI/LFM3-1.7B (https://huggingface.co/LiquidAI/LFM3-1.7B); the original is under the LFM Open License v1.0. It is used for the same test.

## MLX Swift and MLX Swift LM

The MLX engine uses mlx-swift (https://github.com/ml-explore/mlx-swift) and mlx-swift-lm (https://github.com/ml-explore/mlx-swift-lm), MIT License, Copyright (c) Apple Inc.

## Provider and model logos

The monochrome provider and model logos in `Design/Assets.xcassets` (`Logo-*`) come from lobe-icons (https://github.com/lobehub/lobe-icons, `@lobehub/icons-static-svg`), MIT License, Copyright (c) 2023 LobeHub. Version 1.106.0 is pinned in `scripts/logo-add.py`, which adds each mark; `Design/model-brands.json` lists them. The marks are trademarks of their owners and are shown only to identify a model's provider, or the web tool a service offers (`Logo-exa`).

## swift-transformers

Tokenizers come from swift-transformers (https://github.com/huggingface/swift-transformers), Apache License 2.0, Copyright Hugging Face.

## WhisperKit

Speech to text with a downloaded Whisper model uses WhisperKit from argmax-oss-swift (https://github.com/argmaxinc/argmax-oss-swift), MIT License, Copyright (c) 2024 argmax, inc. The Whisper models are OpenAI's (https://github.com/openai/whisper), MIT License, converted to Core ML by argmax (https://huggingface.co/argmaxinc/whisperkit-coreml).

## tinyasr

Speech to text with a downloaded TinyASR language pack uses tinyasr (https://github.com/dkaraush/tinyasr), Telegram's on-device speech recognition library, Apache License 2.0 (https://www.apache.org/licenses/LICENSE-2.0). It is built from a pinned commit by `scripts/tinyasr-build.sh`. The language packs (https://huggingface.co/TelegramMessenger/TinyASR), Apache License 2.0, are downloaded on request and not bundled; they were trained mainly on YODAS v3 (ESPnet, CC BY 3.0, https://huggingface.co/datasets/espnet/yodas3). Each pack comes with Silero VAD (https://github.com/snakers4/silero-vad), MIT License, Copyright (c) 2020-present Silero Team.

## TTSKit and Qwen3-TTS

Spoken replies with a downloaded neural voice use TTSKit from argmax-oss-swift (https://github.com/argmaxinc/argmax-oss-swift), MIT License, Copyright (c) 2024 argmax, inc. The voices are Qwen3-TTS-12Hz-0.6B-CustomVoice (https://huggingface.co/Qwen/Qwen3-TTS-12Hz-0.6B-CustomVoice) from the Qwen team, Apache License 2.0, converted to Core ML by argmax (https://huggingface.co/argmaxinc/ttskit-coreml). The tokenizer files come from Qwen/Qwen3-0.6B (https://huggingface.co/Qwen/Qwen3-0.6B), Apache License 2.0.

## Clerk iOS SDK

Sign-in uses ClerkKit and ClerkKitUI from clerk-ios (https://github.com/clerk/clerk-ios), MIT License, Copyright (c) 2023 Clerk. ClerkKitUI links Nuke (https://github.com/kean/Nuke), MIT License, Copyright (c) 2015-2026 Alexander Grebenyuk, and PhoneNumberKit (https://github.com/PhoneNumberKit/PhoneNumberKit), MIT License, Copyright (c) 2018 Roy Marmelstein and Copyright (c) 2026 Bruno Guidolim and contributors.

Minico M2 (Mincofficial, https://huggingface.co/Mincofficial/Minico-M2-1.7B-GGUF) is a model in the in-app catalog, fine-tuned from LiquidAI/LFM3-1.7B and released under the LFM Open License v1.0. The app downloads it from Hugging Face on request and does not bundle it. Its LICENSE and MODIFICATIONS.md notices are in the model repository. Companies with USD 10M or more in annual revenue cannot use it commercially.
