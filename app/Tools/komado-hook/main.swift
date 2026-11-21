// SPDX-License-Identifier: Apache-2.0
import Foundation
import KomadoHook

let input = FileHandle.standardInput.readDataToEndOfFile()
if let output = Hook.run(input: input, takeUndelivered: Hook.takeFromApp(sessionID:)) {
    print(output)
}
