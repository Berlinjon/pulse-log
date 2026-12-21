import Foundation
import Testing
@testable import CoreDomain
@testable import MoveKitCatalog

@Suite("SVGPathParser & MuscleMapGeometry Tests")
struct MuscleMapGeometryTests {
    @Test("All 16 muscles and both silhouettes parse cleanly within 240x520 viewBox")
    func testAll16MusclesAndBothSilhouettesParseCleanlyWithinViewBox() throws {
        let geometry = try MuscleMapGeometry.loadBundled()

        #expect(geometry.coveredMuscles == Set(MuscleGroup.allCases))
        #expect(MuscleMapGeometry.viewBoxSize.width == 240.0)
        #expect(MuscleMapGeometry.viewBoxSize.height == 520.0)

        func assertCommandsInBounds(_ commands: [SVGPathCommand]) {
            #expect(!commands.isEmpty)
            for cmd in commands {
                for (x, y) in cmd.points {
                    #expect(x >= -5.0 && x <= 245.0, "x out of bounds: \(x)")
                    #expect(y >= -5.0 && y <= 525.0, "y out of bounds: \(y)")
                }
            }
        }

        for side in [BodySide.front, BodySide.back] {
            let sil = geometry.silhouette(for: side)
            assertCommandsInBounds(sil.head)
            assertCommandsInBounds(sil.body)
            #expect(!sil.ears.isEmpty)
            for ear in sil.ears { assertCommandsInBounds(ear) }
            for accent in sil.accents { assertCommandsInBounds(accent) }
        }

        for muscle in MuscleGroup.allCases {
            let frontPaths = geometry.paths(for: muscle, side: .front)
            let backPaths = geometry.paths(for: muscle, side: .back)
            #expect(!(frontPaths.isEmpty && backPaths.isEmpty), "Muscle \(muscle.rawValue) missing paths")
            for p in frontPaths + backPaths {
                assertCommandsInBounds(p)
            }
        }
    }

    @Test("SVGPathParser handles absolute, relative, chained, H/V, Q/C, and compact negative numbers")
    func testSVGPathParserHandlesRelativeAndChainedCommands() throws {
        let cmds = try SVGPathParser.parse("M10 20 l5-10 H30 v15 Q40 40 50 25 C60 10 70 10 80 25 Z")
        #expect(cmds == [
            .moveTo(x: 10, y: 20),
            .lineTo(x: 15, y: 10),
            .lineTo(x: 30, y: 10),
            .lineTo(x: 30, y: 25),
            .quadCurveTo(cx: 40, cy: 40, x: 50, y: 25),
            .cubicCurveTo(c1x: 60, c1y: 10, c2x: 70, c2y: 10, x: 80, y: 25),
            .close,
        ])
    }
}
