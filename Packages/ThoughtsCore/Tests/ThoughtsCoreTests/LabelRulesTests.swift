import Testing

@testable import ThoughtsCore

@Test func labelRules() {
  #expect(LabelRules.problem(with: "agent") == nil)
  #expect(LabelRules.problem(with: "") == .empty)
  #expect(LabelRules.problem(with: "two words") == .whitespace)
  #expect(LabelRules.problem(with: "a,b") == .comma)
  #expect(LabelRules.problem(with: "a/b") == .slash)
  #expect(LabelRules.problem(with: "#a") == .leadingHash)
  #expect(LabelRules.problem(with: "42") == .digitsOnly)
  #expect(LabelRules.problem(with: String(repeating: "a", count: 41)) == .tooLong)
  #expect(LabelRules.canonical("agent", among: ["Agent", "work"]) == "Agent")
  #expect(LabelRules.unique(["Agent", "agent", "work"]) == ["Agent", "work"])
}

@Test func labelProblemMessages() {
  #expect(LabelProblem.whitespace.message == "Label names can't have spaces")
  #expect(LabelProblem.tooLong.message == "Label names can be at most 40 characters")
}
