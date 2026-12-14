import Foundation
import Testing
@testable import MStatLayout

@Suite struct LayoutTests {
    @Test func jsonRoundTrip() throws {
        var layout = MenuLayout.standard
        layout.modules[0].elements.append(MenuElement(.cores))
        layout.modules[1].enabled = false
        let data = try #require(layout.encoded())
        #expect(MenuLayout.load(from: data, legacyEnabled: { _ in nil }) == layout)
    }

    @Test func unknownFieldsAndMissingOptionalsDecode() throws {
        let json = """
        {"modules":[{"kind":"cpu","enabled":true,"future":1,
          "elements":[{"id":"6F1F6A3E-1111-4E2B-9C1A-0A0A0A0A0A0A","kind":"icon"}],
          "sections":[{"id":"cpuCores","visible":false}]}]}
        """
        let layout = MenuLayout.load(from: Data(json.utf8), legacyEnabled: { _ in nil })
        #expect(layout.modules.count == MetricKind.allCases.count)   // missing modules added
        let cpu = layout.module(.cpu)
        #expect(cpu.elements.map(\.kind) == [.icon])
        #expect(cpu.sections.first?.id == .cpuCores)                 // user order kept
        #expect(!cpu.isVisible(.cpuCores))
        #expect(cpu.isVisible(.cpuProcesses))                         // missing section added, visible
    }

    @Test func corruptDataFallsBackToDefault() {
        // Default layouts get fresh element ids: compare structure, not ids.
        let l = MenuLayout.load(from: Data("{".utf8), legacyEnabled: { _ in nil })
        #expect(l.modules.map(\.kind) == MenuLayout.standard.modules.map(\.kind))
        #expect(l.modules.map { $0.elements.map(\.kind) } == MenuLayout.standard.modules.map { $0.elements.map(\.kind) })
    }

    @Test func defaultMatchesFirstDesign() {
        let l = MenuLayout.standard
        #expect(l.modules.map(\.kind) == [.cpu, .memory, .disk, .network, .sensors])
        #expect(l.module(.cpu).elements.map(\.kind) == [.label, .history])
        #expect(l.module(.memory).elements.first?.caption == "MEM")
        #expect(l.module(.network).elements.map(\.kind) == [.rates])
        #expect(l.module(.sensors).elements.first?.secondary == .fanRPM)
        #expect(l.modules.allSatisfy { $0.enabled })
    }

    @Test func legacyMigration() {
        let l = MenuLayout.load(from: nil, legacyEnabled: { $0 == .memory ? false : nil })
        #expect(!l.module(.memory).enabled)
        #expect(l.module(.cpu).enabled)
    }

    @Test func catalogEntriesMakeFreshIDs() {
        let entry = Catalog.entries(for: .cpu)[0]
        #expect(entry.make().id != entry.make().id)
        #expect(Catalog.name(of: MenuElement(.cores), in: .cpu) == "Cœurs")
    }
}

@Suite struct SamplingNeedsTests {
    private func layout(_ edit: (inout MenuLayout) -> Void) -> MenuLayout {
        var l = MenuLayout.standard
        edit(&l)
        return l
    }

    @Test func defaultLayoutIdle() {
        let n = SamplingNeeds.compute(layout: .standard, openPanel: nil)
        #expect(n.sensors)          // sensors item shows temperature + fan
        #expect(n.network)          // network item shows rates
        #expect(!n.gpu)
        #expect(n.diskIO)           // disk module shown: activity history kept
        #expect(!n.processes)
        #expect(!n.sensorsDetailed)
    }

    @Test func noTemperatureShownMeansNoSMC() {
        let l = layout { $0.modules[4].enabled = false }
        #expect(!SamplingNeeds.compute(layout: l, openPanel: nil).sensors)
        #expect(SamplingNeeds.compute(layout: l, openPanel: .cpu).sensors)    // CPU graph card shows temp
        var noTempCards = l
        noTempCards.modules[0].sections = noTempCards.modules[0].sections.map {
            PanelSection($0.id, visible: $0.id == .cpuCores)
        }
        #expect(!SamplingNeeds.compute(layout: noTempCards, openPanel: .cpu).sensors)
    }

    @Test func gpuOnlyWhenUsed() {
        #expect(SamplingNeeds.compute(layout: .standard, openPanel: .cpu).gpu)
        let l = layout { $0.modules[0].elements.append(MenuElement(.value, metric: .gpuUsage)) }
        #expect(SamplingNeeds.compute(layout: l, openPanel: nil).gpu)
    }

    @Test func processesOnlyWithVisibleSection() {
        #expect(SamplingNeeds.compute(layout: .standard, openPanel: .memory).processes)
        let l = layout { l in
            l.modules[1].sections = l.modules[1].sections.map { PanelSection($0.id, visible: !$0.id.isProcesses) }
        }
        #expect(!SamplingNeeds.compute(layout: l, openPanel: .memory).processes)
        #expect(!SamplingNeeds.compute(layout: .standard, openPanel: .network).processes)
    }

    @Test func disabledModulesDoNotCount() {
        let l = layout { $0.modules[3].enabled = false }
        #expect(!SamplingNeeds.compute(layout: l, openPanel: nil).network)
    }

    @Test func detailedSensorsOnlyForAllSensorsCard() {
        #expect(SamplingNeeds.compute(layout: .standard, openPanel: .sensors).sensorsDetailed)
        let l = layout { l in
            l.modules[4].sections = l.modules[4].sections.map { PanelSection($0.id, visible: $0.id != .sensorsAll) }
        }
        #expect(!SamplingNeeds.compute(layout: l, openPanel: .sensors).sensorsDetailed)
    }
}

@Suite struct AppearanceTests {
    @Test func elementColorStoredForm() {
        #expect(ElementColor(stored: nil) == .automatic)
        #expect(ElementColor(stored: "mono") == .monochrome)
        #expect(ElementColor(stored: "theme") == .theme)
        #expect(ElementColor(stored: "#FF8800") == .custom("#FF8800"))
        #expect(ElementColor(stored: "garbage") == .automatic)
        var e = MenuElement(.ring, metric: .cpuTotal)
        e.colorMode = .custom("#00FF00")
        #expect(e.color == "#00FF00")
    }

    @Test func hexRoundTrip() throws {
        let c = try #require(Hex.components("#3D8FFF"))
        #expect(Hex.string(r: c.r, g: c.g, b: c.b) == "#3D8FFF")
        #expect(Hex.components("12345") == nil)
    }

    @Test func themeAndOverridesPersist() throws {
        var l = MenuLayout.standard
        l.theme = .sunset
        l.coloredMenuBar = true
        l.modules[0].colors = [.user: "#FF0000"]
        let back = MenuLayout.load(from: try #require(l.encoded()), legacyEnabled: { _ in nil })
        #expect(back.themeID == .sunset)
        #expect(back.isMenuBarColored)
        #expect(back.module(.cpu).colors?[.user] == "#FF0000")
        #expect(MenuLayout.standard.themeID == .system)
    }
}

