import Testing
import CanicaCore
@testable import Canica

@Suite struct ActionCatalogTests {
    private let simpleActions: [Action] = [
        .passThrough, .missionControl, .appExpose, .showDesktop, .previousDesktop, .nextDesktop,
        .browserBack, .browserForward, .volumeUp, .volumeDown, .mute, .playPause, .nextTrack, .previousTrack,
    ]

    @Test func everyActionIsOfferedExactlyOnce() {
        let offered = ActionCatalog.groups.flatMap(\.actions)
        #expect(offered.count == simpleActions.count)
        #expect(Set(offered) == Set(simpleActions))
    }

    @Test func defaultComesFirstAndAloneInAGroupWithoutTitle() {
        let first = ActionCatalog.groups[0]
        #expect(first.title == nil)
        #expect(first.actions == [.passThrough])
    }

    @Test func otherGroupsHaveATitleAndKeepAUsefulOrder() {
        let titled = ActionCatalog.groups.dropFirst()
        #expect(titled.allSatisfy { $0.title != nil && !$0.actions.isEmpty })
        #expect(titled.map(\.title) == ["Desktops and windows", "Navigation", "Media"])
        #expect(ActionCatalog.groups[1].actions == [.missionControl, .appExpose, .showDesktop, .previousDesktop, .nextDesktop])
    }

    @Test func passThroughIsDefaultInTheListAndNothingAssignedOnTheLabel() {
        #expect(ActionCatalog.listTitle(for: .passThrough) == .key("Default"))
        #expect(ActionCatalog.labelTitle(for: .passThrough) == .key("Nothing assigned"))
        #expect(ActionCatalog.listTitle(for: .mute) == ActionCatalog.labelTitle(for: .mute))
    }

    @Test func aShortcutIsShownAsItsKeysAndNeverTranslated() {
        let combo = KeyCombo(keyCode: 0, modifiers: [.command, .shift], keyLabel: "A")
        #expect(ActionCatalog.labelTitle(for: .shortcut(combo)) == .verbatim("⇧⌘A"))
        #expect(ActionCatalog.listTitle(for: .shortcut(combo)) == .verbatim("⇧⌘A"))
    }

    @Test func everyActionHasANonEmptyTitle() {
        for action in simpleActions {
            guard case .key(let key) = ActionCatalog.listTitle(for: action) else {
                Issue.record("\(action) should have a translatable title"); continue
            }
            #expect(!key.isEmpty)
        }
    }

    @Test func controlTitlesAreDistinct() {
        let titles = Control.allCases.map(ActionCatalog.title(for:))
        #expect(Set(titles).count == Control.allCases.count)
        #expect(ActionCatalog.title(for: .back) == "Back")
        #expect(ActionCatalog.title(for: .wheelClick) == "Wheel click")
    }
}
