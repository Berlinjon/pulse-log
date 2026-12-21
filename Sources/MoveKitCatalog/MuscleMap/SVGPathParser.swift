import Foundation

public enum SVGPathCommand: Equatable, Sendable {
    case moveTo(x: Double, y: Double)
    case lineTo(x: Double, y: Double)
    case cubicCurveTo(c1x: Double, c1y: Double, c2x: Double, c2y: Double, x: Double, y: Double)
    case quadCurveTo(cx: Double, cy: Double, x: Double, y: Double)
    case close

    public var points: [(Double, Double)] {
        switch self {
        case let .moveTo(x, y), let .lineTo(x, y):
            return [(x, y)]
        case let .quadCurveTo(cx, cy, x, y):
            return [(cx, cy), (x, y)]
        case let .cubicCurveTo(c1x, c1y, c2x, c2y, x, y):
            return [(c1x, c1y), (c2x, c2y), (x, y)]
        case .close:
            return []
        }
    }
}

public enum SVGPathParseError: Error, Equatable, Sendable {
    case unexpectedCharacter(Character)
    case missingNumber(command: Character)
    case unsupportedCommand(Character)
    case missingInitialCommand
}

public enum SVGPathParser {
    public static func parse(_ d: String) throws -> [SVGPathCommand] {
        let tokens = try tokenize(d)
        var commands: [SVGPathCommand] = []
        var idx = 0
        var curX = 0.0
        var curY = 0.0
        var startX = 0.0
        var startY = 0.0
        var activeCommand: Character?

        func nextNumber(for cmd: Character) throws -> Double {
            guard idx < tokens.count, case let .number(v) = tokens[idx] else {
                throw SVGPathParseError.missingNumber(command: cmd)
            }
            idx += 1
            return v
        }

        while idx < tokens.count {
            let cmd: Character
            if case let .command(c) = tokens[idx] {
                cmd = c
                activeCommand = c
                idx += 1
            } else if let prev = activeCommand {
                // Subsequent coordinate pairs after M/m become implicit L/l
                if prev == "M" {
                    cmd = "L"
                } else if prev == "m" {
                    cmd = "l"
                } else {
                    cmd = prev
                }
            } else {
                throw SVGPathParseError.missingInitialCommand
            }

            switch cmd {
            case "M":
                let x = try nextNumber(for: cmd)
                let y = try nextNumber(for: cmd)
                curX = x; curY = y; startX = x; startY = y
                commands.append(.moveTo(x: curX, y: curY))
            case "m":
                let dx = try nextNumber(for: cmd)
                let dy = try nextNumber(for: cmd)
                curX += dx; curY += dy; startX = curX; startY = curY
                commands.append(.moveTo(x: curX, y: curY))
            case "L":
                let x = try nextNumber(for: cmd)
                let y = try nextNumber(for: cmd)
                curX = x; curY = y
                commands.append(.lineTo(x: curX, y: curY))
            case "l":
                let dx = try nextNumber(for: cmd)
                let dy = try nextNumber(for: cmd)
                curX += dx; curY += dy
                commands.append(.lineTo(x: curX, y: curY))
            case "H":
                curX = try nextNumber(for: cmd)
                commands.append(.lineTo(x: curX, y: curY))
            case "h":
                curX += try nextNumber(for: cmd)
                commands.append(.lineTo(x: curX, y: curY))
            case "V":
                curY = try nextNumber(for: cmd)
                commands.append(.lineTo(x: curX, y: curY))
            case "v":
                curY += try nextNumber(for: cmd)
                commands.append(.lineTo(x: curX, y: curY))
            case "C":
                let c1x = try nextNumber(for: cmd), c1y = try nextNumber(for: cmd)
                let c2x = try nextNumber(for: cmd), c2y = try nextNumber(for: cmd)
                let x = try nextNumber(for: cmd), y = try nextNumber(for: cmd)
                curX = x; curY = y
                commands.append(.cubicCurveTo(c1x: c1x, c1y: c1y, c2x: c2x, c2y: c2y, x: x, y: y))
            case "c":
                let c1x = curX + (try nextNumber(for: cmd)), c1y = curY + (try nextNumber(for: cmd))
                let c2x = curX + (try nextNumber(for: cmd)), c2y = curY + (try nextNumber(for: cmd))
                let x = curX + (try nextNumber(for: cmd)), y = curY + (try nextNumber(for: cmd))
                curX = x; curY = y
                commands.append(.cubicCurveTo(c1x: c1x, c1y: c1y, c2x: c2x, c2y: c2y, x: x, y: y))
            case "Q":
                let cx = try nextNumber(for: cmd), cy = try nextNumber(for: cmd)
                let x = try nextNumber(for: cmd), y = try nextNumber(for: cmd)
                curX = x; curY = y
                commands.append(.quadCurveTo(cx: cx, cy: cy, x: x, y: y))
            case "q":
                let cx = curX + (try nextNumber(for: cmd)), cy = curY + (try nextNumber(for: cmd))
                let x = curX + (try nextNumber(for: cmd)), y = curY + (try nextNumber(for: cmd))
                curX = x; curY = y
                commands.append(.quadCurveTo(cx: cx, cy: cy, x: x, y: y))
            case "Z", "z":
                curX = startX; curY = startY
                commands.append(.close)
                activeCommand = nil
            default:
                throw SVGPathParseError.unsupportedCommand(cmd)
            }
        }
        return commands
    }

    private enum Token {
        case command(Character)
        case number(Double)
    }

    private static func tokenize(_ input: String) throws -> [Token] {
        var tokens: [Token] = []
        let chars = Array(input)
        var i = 0

        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace || c == "," {
                i += 1
                continue
            }
            if c.isLetter && c != "e" && c != "E" {
                tokens.append(.command(c))
                i += 1
                continue
            }
            if c.isNumber || c == "-" || c == "+" || c == "." {
                var numStr = ""
                var hasDot = false
                var hasExp = false
                if c == "-" || c == "+" {
                    numStr.append(c)
                    i += 1
                }
                while i < chars.count {
                    let ch = chars[i]
                    if ch.isNumber {
                        numStr.append(ch)
                        i += 1
                    } else if ch == "." && !hasDot && !hasExp {
                        hasDot = true
                        numStr.append(ch)
                        i += 1
                    } else if (ch == "e" || ch == "E") && !hasExp {
                        hasExp = true
                        numStr.append(ch)
                        i += 1
                        if i < chars.count && (chars[i] == "+" || chars[i] == "-") {
                            numStr.append(chars[i])
                            i += 1
                        }
                    } else {
                        break
                    }
                }
                guard let value = Double(numStr) else {
                    throw SVGPathParseError.unexpectedCharacter(c)
                }
                tokens.append(.number(value))
                continue
            }
            throw SVGPathParseError.unexpectedCharacter(c)
        }
        return tokens
    }
}
