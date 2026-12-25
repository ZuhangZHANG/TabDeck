import AppKit
import XCTest
import DeckKit
@testable import TabDeck

/// Opt-in, repeatable CPU measurements on the real view / Core Animation model
/// layers. No screen capture or compositor timings are included in these numbers.
final class PerformanceTests: XCTestCase {
    @MainActor func testSampleFootprint() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TABDECK_BENCH"] == "1", "Run with TABDECK_BENCH=1")
        func footprint() -> UInt64 {
            var info = task_vm_info_data_t()
            var n = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
            let result = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) {
                    task_info(mach_task_self_,task_flavor_t(TASK_VM_INFO),$0,&n)
                }
            }
            return result == KERN_SUCCESS ? info.phys_footprint : 0
        }
        let initial = footprint()
        let view = DeckView(miniature:true)
        view.frame = CGRect(x:0,y:0,width:584,height:283)
        autoreleasepool { view.prepare(Samples.makeCards(miniature:true), index:0,demo:true) }
        let images = view.cards.compactMap { $0.preview }
        let bytes = images.map { $0.bytesPerRow * $0.height }.reduce(0,+)
        let open = footprint()
        view.clear()
        CATransaction.flush()
        print("IMAGES bytes=\(bytes) initial=\(initial) open=\(open)")
    }

    @MainActor func testDeckWorkload() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TABDECK_BENCH"] == "1", "Run with TABDECK_BENCH=1")
        let view = DeckView()
        view.frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let samples = Samples.cards
        let cards = (0..<36).map { index -> Card in
            let c = samples[index % samples.count]
            return Card(pid: Int32(index+1), name: c.name, icon: c.icon, tint: c.tint, preview: c.preview)
        }

        func run(_ label: String, _ count: Int, _ body: (Int) -> Void) {
            var elapsed = [Double]()
            elapsed.reserveCapacity(count)
            for i in 0..<(count+120) {
                let before = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                autoreleasepool { body(i) }
                let cost = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - before) / 1000
                if i >= 120 { elapsed.append(cost) }
            }
            elapsed.sort()
            let mean = elapsed.reduce(0,+)/Double(count)
            print("BENCH \(label) n=\(count) avg_us=\(String(format:"%.2f", mean)) p95_us=\(String(format:"%.2f",elapsed[count*95/100]))")
        }
        view.prepare(cards, index: 0, demo: false, interactive: true)
        for mode in DeckKit.Layout.allCases {
            view.changeMode(mode, animate: false)
            view.dragReveal(1, sideways: 0)
            run(mode.name, 2400) { i in
                view.setPosition(Double(abs((i % 1120)-560))/16, instant: true)
            }
        }
        view.clear()
        view.changeMode(.stack, animate:false)
        run("tap", 400) { i in
            view.prepare(cards, index: 1, demo: false, deferReveal: true)
            view.commitShortcut()
            view.clear()
        }
        run("open", 200) { _ in
            view.prepare(cards, index: 0, demo: false, interactive:true)
            view.clear()
        }
    }
}
