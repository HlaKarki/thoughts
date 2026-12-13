import Testing

@testable import ThoughtsCore

@Test func parsesLabelTokens() {
  let query = SearchQuery("label:agent LABEL:\"Work\" fix")
  #expect(query.filters.labels == ["agent", "Work"])
  #expect(query.terms.map(\.text) == ["fix"])
}

@Test func emptyLabelTokenAddsNoFilter() {
  #expect(SearchQuery("label:").filters.labels.isEmpty)
  #expect(SearchQuery("label:\"\"").filters.labels.isEmpty)
}
