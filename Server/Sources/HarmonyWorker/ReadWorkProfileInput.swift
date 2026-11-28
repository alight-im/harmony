import Kten

/// The arguments of the librarian's `read_work_profile`: none.
struct ReadWorkProfileInput: KtenSchemaProviding {
  static var ktenSchema: KtenSchema { .object(fields: []) }
}
