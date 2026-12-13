// SPDX-License-Identifier: Apache-2.0

/// A value of the contract that a later version of v1 may extend (D-129). It decodes whatever the
/// server sends: `known` is nil for a value this app does not know, and `rawValue` keeps it.
public protocol OpenValue: Hashable {
    associatedtype Known: RawRepresentable & Hashable where Known.RawValue == String
    var value1: Known? { get }
    var value2: String? { get }
    init(value1: Known?, value2: String?)
}

extension OpenValue {
    /// A value this app knows, set the way decoding sets it, so that it equals a decoded one.
    public init(_ known: Known) {
        self.init(value1: known, value2: known.rawValue)
    }

    public var known: Known? { value1 }

    public var rawValue: String { value1?.rawValue ?? value2 ?? "" }
}

extension Components.Schemas.QuestionKind: OpenValue {}
extension Components.Schemas.Urgency: OpenValue {}
extension Components.Schemas.LinkKind: OpenValue {}
extension Components.Schemas.AnswerRoute: OpenValue {}
extension Components.Schemas.QuestionState: OpenValue {}
extension Components.Schemas.ReplyKind: OpenValue {}
extension Components.Schemas.ProblemCode: OpenValue {}
extension Components.Schemas.ImageAssetFields.MediaTypePayload: OpenValue {}
extension Components.Schemas.ImageAssetRef.MediaTypePayload: OpenValue {}
