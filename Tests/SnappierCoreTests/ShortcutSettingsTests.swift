import Foundation
import Testing
@testable import SnappierCore

@Suite struct ShortcutSettingsTests {
    @Test func escapeIsReservedEverywhere() {
        for group in ShortcutGroup.allCases {
            #expect(ShortcutRules.problem(key: KeyCombo.Named.escape, modifiers: [], in: group) == .escapeIsReserved)
            #expect(ShortcutRules.problem(key: KeyCombo.Named.escape, modifiers: .command, in: group) == .escapeIsReserved)
        }
    }

    @Test func globalShortcutsNeedCommandOptionOrControl() {
        #expect(ShortcutRules.problem(key: "3", modifiers: [], in: .global) == .needsModifier)
        #expect(ShortcutRules.problem(key: "3", modifiers: .shift, in: .global) == .needsModifier)
        #expect(ShortcutRules.problem(key: "3", modifiers: [.option, .shift], in: .global) == nil)
        #expect(ShortcutRules.problem(key: "3", modifiers: .control, in: .global) == nil)
        #expect(ShortcutRules.problem(key: ".", modifiers: .shift, in: .recording) == .needsModifier)
        #expect(ShortcutRules.problem(key: ".", modifiers: .command, in: .recording) == nil)
    }

    @Test func singleKeysAreFineInsideSnappier() {
        for group in [ShortcutGroup.overlay, .editor, .history] {
            #expect(ShortcutRules.problem(key: "r", modifiers: [], in: group) == nil)
            #expect(ShortcutRules.problem(key: KeyCombo.Named.space, modifiers: [], in: group) == nil)
        }
    }

    @Test func ownerFindsTheOtherActionInTheGroup() {
        let keymap = Keymap<EditorAction>.editorDefaults
        let owner = ShortcutRules.owner(of: KeyCombo("r"), in: keymap.bindings, excluding: .toolArrow, order: EditorAction.allCases)
        #expect(owner == .toolRectangle)
        // Typing an action's own key again isn't a conflict.
        #expect(ShortcutRules.owner(of: KeyCombo("r"), in: keymap.bindings, excluding: .toolRectangle, order: EditorAction.allCases) == nil)
        #expect(ShortcutRules.owner(of: KeyCombo("q"), in: keymap.bindings, excluding: .toolArrow, order: EditorAction.allCases) == nil)
    }

    @Test func sameKeyInDifferentGroupsIsAllowed() {
        // C crops in the Editor and copies in History: each group is checked on its own.
        #expect(Keymap<EditorAction>.editorDefaults.action(for: KeyCombo("c")) == .toolCrop)
        #expect(Keymap<HistoryAction>.historyDefaults.action(for: KeyCombo("c")) == .copy)
    }

    @Test func defaultsHaveNoConflictsWithinAGroup() {
        func assertUnique<A>(_ keymap: Keymap<A>) {
            let combos = Array(keymap.bindings.values)
            #expect(Set(combos).count == combos.count)
        }
        assertUnique(Keymap<EditorAction>.editorDefaults)
        assertUnique(Keymap<HistoryAction>.historyDefaults)
        assertUnique(Keymap<OverlayAction>.overlayDefaults)
    }

    @Test func overridesRoundTripThroughJSON() throws {
        var keymap = Keymap<EditorAction>.editorDefaults
        keymap.bind(.toolRectangle, to: KeyCombo("q"))
        keymap.bind(.toolArrow, to: nil)
        let overrides = keymap.overrides(relativeTo: .editorDefaults)
        #expect(overrides.count == 2)
        let data = try #require(KeymapCoding.encode(overrides))
        let restored = Keymap<EditorAction>.restoring(KeymapCoding.decode(data), over: .editorDefaults)
        #expect(restored.combo(for: .toolRectangle) == KeyCombo("q"))
        #expect(restored.combo(for: .toolArrow) == nil)
        #expect(restored.combo(for: .toolPen) == KeyCombo("p"))
    }

    @Test func unchangedKeymapHasNoOverrides() {
        #expect(Keymap<HistoryAction>.historyDefaults.overrides(relativeTo: .historyDefaults).isEmpty)
    }

    @Test func unknownActionsAndBadDataAreIgnored() {
        let restored = Keymap<OverlayAction>.restoring(["noSuchAction": KeyCombo("x")], over: .overlayDefaults)
        #expect(restored.bindings == Keymap<OverlayAction>.overlayDefaults.bindings)
        #expect(KeymapCoding.decode(Data("not json".utf8)).isEmpty)
        #expect(KeymapCoding.decode(nil).isEmpty)
    }

    @Test func everyActionHasATitle() {
        #expect(EditorAction.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(HistoryAction.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(OverlayAction.allCases.allSatisfy { !$0.title.isEmpty })
    }
}
