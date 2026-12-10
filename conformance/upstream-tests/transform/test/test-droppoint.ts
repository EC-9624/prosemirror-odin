import {doc, blockquote, p, li, ul} from "prosemirror-test-builder"
import {dropPoint} from "prosemirror-transform"
import {Node} from "prosemirror-model"
import ist from "ist"

function tag(node: Node, tag: string): number {
  let value = (node as any).tag?.[tag]
  if (value == null) throw new Error(`Missing tag ${tag} on ${node}`)
  return value
}

function test(input: Node, slice: Node, expect: number | null) {
  ist(dropPoint(input, tag(input, "a"), slice.slice(tag(slice, "a"), tag(slice, "b"))), expect)
}

describe("dropPoint", () => {
  it("finds a point right at the given location", () => {
    test(doc(p("a<a>")), p("<a>b<b>"), 2) 
  })

  it("finds a point in a parent node", () => {
    test(doc(blockquote(p("a<a>"), p("b"))), doc("<a>", p("c"), "<b>"), 4)
  })

  it("prefers the side closer to the given position", () => {
    test(doc(blockquote(p("<a>a"), p("b"))), doc("<a>", p("c"), "<b>"), 1)
  })

  it("will try the position on the other side of a parent", () => {
    test(doc(ul(li(p("<a>a")))), doc("<a>", ul(li(p("b"))), "<b>"), 5)
  })

  it("allows the slice to be wrapped", () => {
    test(doc(p("a"), "<a>", p("b")), doc("<a>", li(p("c")), "<b>"), 3)
  })

  it("prefers positions that don't require wrapping", () => {
    test(doc(ul(li(p("a"), "<a>", p("bc")))), doc("<a>", li(p("c")), "<b>"), 1)
  })

})
