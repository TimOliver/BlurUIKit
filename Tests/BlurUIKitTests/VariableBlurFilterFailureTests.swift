import XCTest
import UIKit
#if SWIFT_PACKAGE
@testable import BlurUIKit
#else
@testable import BlurUIKitExample
#endif

final class VariableBlurFilterFailureTests: XCTestCase {
    @MainActor
    func testFailedReplacementPreservesCustomBlurAndRetriesPendingRadius() throws {
        let provider = BlurFilterProvider.shared
        defer { BlurFilterProvider.shared = provider }
        let window = makePinnedWindow()
        defer { window.isHidden = true }
        let blur = VariableBlurView(frame: CGRect(x: 0, y: 0, width: 280, height: 200))
        window.addSubview(blur)
        blur.layoutIfNeeded()
        let effect = try effectView(in: blur)
        let backdrop = try XCTUnwrap(BlurFilterProvider.findBackdropView(in: effect))
        let original = try filter(on: backdrop)
        let originalRadius = original.value(forKey: "inputRadius") as? CGFloat
        XCTAssertEqual(original.value(forKey: "name") as? String, "variableBlur")

        BlurFilterProvider.shared = BlurFilterProvider(discover: { { _ in nil } })
        blur.maximumBlurRadius = 20
        blur.layoutIfNeeded()

        XCTAssertTrue(try filter(on: backdrop) === original)
        XCTAssertEqual(original.value(forKey: "inputRadius") as? CGFloat, originalRadius)
        XCTAssertTrue(try overlay(in: effect).isHidden)

        BlurFilterProvider.shared = provider
        blur.setNeedsLayout()
        blur.layoutIfNeeded()

        XCTAssertFalse(try filter(on: backdrop) === original)
        XCTAssertEqual(try filter(on: backdrop).value(forKey: "inputRadius") as? CGFloat, 20)
    }

    @MainActor
    func testSystemMaterialIsRestoredIfUIKitReplacesTheCustomFilterDuringFailure() throws {
        let provider = BlurFilterProvider.shared
        defer { BlurFilterProvider.shared = provider }
        let window = makePinnedWindow()
        defer { window.isHidden = true }
        let blur = VariableBlurView(frame: CGRect(x: 0, y: 0, width: 280, height: 200))
        window.addSubview(blur)
        blur.layoutIfNeeded()
        let effect = try effectView(in: blur)
        let backdrop = try XCTUnwrap(BlurFilterProvider.findBackdropView(in: effect))
        XCTAssertEqual(try filter(on: backdrop).value(forKey: "name") as? String, "variableBlur")

        let systemEffect = UIVisualEffectView(effect: UIBlurEffect(style: .regular))
        let systemBackdrop = try XCTUnwrap(BlurFilterProvider.findBackdropView(in: systemEffect))
        let systemFilters = try XCTUnwrap(systemBackdrop.layer.filters as? [NSObject])
        XCTAssertFalse(systemFilters.isEmpty)
        // Retain the old filter to ensure recovery tests the actual layer, not just the weak cache.
        let original = try filter(on: backdrop)
        BlurFilterProvider.shared = BlurFilterProvider(discover: { { _ in nil } })
        backdrop.layer.filters = systemFilters
        blur.setNeedsLayout()
        blur.layoutIfNeeded()

        assertFilters(systemFilters, on: backdrop)
        XCTAssertFalse(try overlay(in: effect).isHidden)

        BlurFilterProvider.shared = provider
        blur.setNeedsLayout()
        blur.layoutIfNeeded()

        XCTAssertEqual(try filter(on: backdrop).value(forKey: "name") as? String, "variableBlur")
        XCTAssertFalse(try filter(on: backdrop) === original)
        XCTAssertTrue(try overlay(in: effect).isHidden)
        withExtendedLifetime(systemEffect) {}
    }

    // Native visionOS apps get a second backdrop and tint stacked over the first pair. Only the
    // last backdrop draws, so it needs the filter, and everything else has to be hidden.
    // UIKit won't let us add subviews to an effect view, so a subclass reports the extra ones.
    @MainActor
    func testLastBackdropGetsTheFilterAndTheRestOfTheMaterialIsHidden() throws {
        let provider = BlurFilterProvider.shared
        defer { BlurFilterProvider.shared = provider }
        let window = makePinnedWindow()
        defer { window.isHidden = true }
        let blur = VariableBlurView(frame: CGRect(x: 0, y: 0, width: 280, height: 200))
        let effect = try effectView(in: blur)
        object_setClass(effect, StackedMaterialEffectView.self)
        let drawingBackdrop = StackedMaterialEffectView.upperBackdrop
        window.addSubview(blur)
        blur.layoutIfNeeded()

        XCTAssertGreaterThanOrEqual(effect.subviews.count, 4)
        XCTAssertEqual(try filter(on: drawingBackdrop).value(forKey: "name") as? String, "variableBlur")
        XCTAssertEqual(effect.subviews.filter { !$0.isHidden }, [drawingBackdrop])

        // Losing the custom filter brings the whole native material back
        BlurFilterProvider.shared = BlurFilterProvider(discover: { { _ in nil } })
        drawingBackdrop.layer.filters = nil
        blur.setNeedsLayout()
        blur.layoutIfNeeded()
        XCTAssertFalse(effect.subviews.contains { $0.isHidden })
    }

    @MainActor
    private func effectView(in blur: VariableBlurView) throws -> UIVisualEffectView {
        try XCTUnwrap(blur.subviews.compactMap { $0 as? UIVisualEffectView }.first)
    }

    @MainActor
    private func overlay(in effect: UIVisualEffectView) throws -> UIView {
        try XCTUnwrap(BlurFilterProvider.findSubview(in: effect, containing: "subview"))
    }

    @MainActor
    private func filter(on backdrop: UIView) throws -> NSObject {
        try XCTUnwrap(backdrop.layer.filters?.first as? NSObject)
    }

    @MainActor
    private func assertFilters(_ expected: [NSObject], on backdrop: UIView,
                               file: StaticString = #filePath, line: UInt = #line) {
        let actual = backdrop.layer.filters?.compactMap { $0 as? NSObject } ?? []
        XCTAssertEqual(actual.count, expected.count, file: file, line: line)
        for (actual, expected) in zip(actual, expected) {
            XCTAssertTrue(actual === expected, file: file, line: line)
        }
    }
}

/// An effect view that reports a second backdrop and tint above its own, as native visionOS does.
/// It has no stored properties, so an existing effect view can be switched to this class.
private final class StackedMaterialEffectView: UIVisualEffectView {
    final class StandInBackdropView: UIView {}
    static let upperBackdrop = StandInBackdropView()
    static let upperTint = UIView()

    override var subviews: [UIView] { super.subviews + [Self.upperBackdrop, Self.upperTint] }
}
