#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
zsh build.sh
flags=(-swift-version 5 -O -target arm64-apple-macos14.0 -module-cache-path "$PWD/build/module-cache")
xcrun swiftc $flags Sources/{Models,OCR,Selection,WorkerClient,Recognition,SetupModel,SetupView}.swift \
  Tests/{SelfTests,InteractionTests,RecognitionTests,SetupTests}.swift Tests/Runner/main.swift -o build/ClipOCRTests
build/ClipOCRTests --interaction-tests
build/ClipOCRTests --self-test
xcrun swiftc $flags Sources/{Models,WorkerClient}.swift Tests/Resources/main.swift -o build/ClipOCRResourceTests
build/ClipOCRResourceTests
