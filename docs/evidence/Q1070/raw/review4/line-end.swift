// What a whole-line selection hands over, and what is left after the shown text goes over it.
// Uses the system text view only, none of Hear Me's code. The trimming is what TextRules.postProcess does to the result.
import AppKit

func show(_ s: String) -> String { s.replacingOccurrences(of: "\n", with: "⏎") }

func run(_ name: String, _ text: String, line: Int, result: String) {
    let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
    view.string = text
    view.setSelectedRange(NSRange(location: line, length: 0))
    view.selectParagraph(nil)       // what a triple click does
    let selected = (view.string as NSString).substring(with: view.selectedRange())
    let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
    view.insertText(trimmed, replacementRange: view.selectedRange())
    print("\(name)\n  before:   \(show(text))\n  selected: [\(show(selected))]\n  after:    \(show(view.string))")
}

run("two commands", "npm run lint\nnpm run build\n", line: 0, result: "npm run test\n")
run("two paragraphs", "明天的會議改到下午三點開始。\n請大家先看附件。\n", line: 0, result: "會議改到明天下午三點。\n")
run("indented Python", "def area(w, h):\n    r = w * h\n    return r\n", line: 18, result: "    r = 2 * w * h\n")
