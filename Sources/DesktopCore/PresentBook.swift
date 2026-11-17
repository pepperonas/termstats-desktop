import Foundation

/// The bookkeeping of a display's two swapped surfaces: which surface is on screen, the rows each
/// surface has missed since it was last written (a frame's dirty rows describe the change since
/// the frame the OTHER surface shows), and whether a surface must be redrawn in full. A forced
/// present (after a pause) marks BOTH surfaces: the one written now and the other one at its
/// next write. A fresh book (new windows, e.g. after a rebuild) starts the same way: both
/// surfaces have every row pending and a full redraw due - the shared core's dirty rows describe
/// only the change since ITS last frame, not what the new surfaces lack. (The blitters' own
/// first-blit rule would cover it too; this contract does not depend on it.)
public struct PresentBook: Sendable {
    public let rows: Int
    public private(set) var front = -1
    private var pending: [[Bool]]
    private var forceNext = [true, true]

    public init(rows: Int) {
        self.rows = max(0, rows)
        pending = Array(repeating: Array(repeating: true, count: max(0, rows)), count: 2)
    }

    /// What to write for this frame: the surface, the rows to scan and whether the blitter must
    /// redraw every cell; nil when the screen already shows it.
    public mutating func prepare(dirty: [Int], force: Bool, alphasChanged: Bool, behind: Bool)
        -> (back: Int, scan: [Int], force: Bool)? {
        for i in 0..<2 {
            if force {
                pending[i] = Array(repeating: true, count: rows)
                forceNext[i] = true
            } else {
                for row in dirty where row >= 0 && row < rows { pending[i][row] = true }
            }
        }
        if !force && front >= 0 && dirty.isEmpty && !alphasChanged && !behind { return nil }
        let back = front < 0 ? 0 : 1 - front
        return (back, (0..<rows).filter { pending[back][$0] }, forceNext[back])
    }

    /// `back` was written and is on screen now.
    public mutating func presented(_ back: Int) {
        pending[back] = Array(repeating: false, count: rows)
        forceNext[back] = false
        front = back
    }
}
