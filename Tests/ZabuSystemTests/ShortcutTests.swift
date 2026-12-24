import AppKit
import Carbon.HIToolbox
import Testing
import ZabuCore
@testable import ZabuSystem

@Suite(.language(.thai)) struct ShortcutTests {
    @Test(.language(.english)) func theMicKeyHasAnEnglishName() {
        #expect(Shortcut.name(of: .micKey) == "Mic key (F5)")
    }


    @Test func acceptsModifiersAndFunctionKeys() {
        #expect(Shortcut.hotkey(keyCode: UInt16(kVK_Space), modifiers: [.option]) == .combo(keyCode: 49, carbonModifiers: UInt32(optionKey)))
        #expect(Shortcut.hotkey(keyCode: UInt16(kVK_F6), modifiers: [.function]) == .combo(keyCode: UInt32(kVK_F6), carbonModifiers: 0))
    }
    @Test func theMicKeyWithOptionIsRecognised() {
        // Zabu turns the mic key into F18.
        #expect(Shortcut.hotkey(keyCode: UInt16(kVK_F18), modifiers: [.option]) == .optionMicKey)
        #expect(Shortcut.hotkey(keyCode: UInt16(kVK_F18), modifiers: [.option, .function]) == .optionMicKey)
        #expect(Shortcut.hotkey(keyCode: UInt16(kVK_F18), modifiers: [.option, .shift]) != .optionMicKey)
    }
    @Test func rejectsKeysNeededForTyping() {
        #expect(Shortcut.hotkey(keyCode: UInt16(kVK_ANSI_A), modifiers: []) == nil)
        #expect(Shortcut.hotkey(keyCode: UInt16(kVK_ANSI_A), modifiers: [.shift]) == nil)
        #expect(Shortcut.hotkey(keyCode: UInt16(kVK_Escape), modifiers: [.command]) == nil)
    }
    @Test func rejectsCommonAppShortcuts() {
        // ⌘V would stop paste from working everywhere, including Zabu's own.
        #expect(Shortcut.hotkey(keyCode: UInt16(kVK_ANSI_V), modifiers: [.command]) == nil)
        #expect(Shortcut.hotkey(keyCode: UInt16(kVK_ANSI_Z), modifiers: [.command, .shift]) == nil)
        // ⌃C stops a program in Terminal.
        #expect(Shortcut.hotkey(keyCode: UInt16(kVK_ANSI_C), modifiers: [.control]) == nil)
        #expect(Shortcut.hotkey(keyCode: UInt16(kVK_ANSI_C), modifiers: [.control, .shift]) != nil)
        #expect(Shortcut.hotkey(keyCode: UInt16(kVK_ANSI_V), modifiers: [.command, .option]) != nil)
        #expect(Shortcut.hotkey(keyCode: UInt16(kVK_F6), modifiers: [.command]) != nil)
    }
    @Test func names() {
        #expect(Shortcut.name(of: .micKey) == "ปุ่มไมค์ (F5)")
        #expect(Shortcut.name(of: .fn) == "Fn / 🌐")
        #expect(Shortcut.name(of: .optionMicKey) == "⌥F5" && Shortcut.shortName(of: .optionMicKey) == "⌥F5")
        #expect(Shortcut.name(of: Hotkey.aiDefault(besides: .fn)) == "⌥⇧Space")
        #expect(Shortcut.name(of: .combo(keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(controlKey | optionKey))) == "⌃⌥Space")
        #expect(Shortcut.name(of: .combo(keyCode: UInt32(kVK_F6), carbonModifiers: 0)) == "F6")
    }
}
