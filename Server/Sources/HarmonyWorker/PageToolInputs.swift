import Kten

/// The arguments of `page_list`: none.
struct PageListInput: KtenSchemaProviding {
  static var ktenSchema: KtenSchema { .object(fields: []) }
}

/// The arguments of `page_read`.
struct PageReadInput: KtenSchemaProviding {
  /// The page's id, as `page_list` gives it.
  var page: String

  static var ktenSchema: KtenSchema { .object(fields: [KtenField("page", schema: .string)]) }
}

/// The arguments of `page_create` and `page_update`.
struct PageXMLInput: KtenSchemaProviding {
  /// The whole page in the XML form (docs/PAGES.md, The XML form).
  var xml: String

  static var ktenSchema: KtenSchema { .object(fields: [KtenField("xml", schema: .string)]) }
}
