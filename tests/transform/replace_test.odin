#+feature dynamic-literals
package transform_tests

import b "../builders"
import "pm:model"
import tx "pm:transform"
import "core:testing"

// Upstream: transform/test/test-trans.ts

// Case: Transform / replace / can delete text
@(test)
transform_replace_can_delete_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("hell<a>o y<b>ou")))

	replace_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.p("hell<a><b>ou")))
}

// Case: Transform / replace / can join blocks
@(test)
transform_replace_can_join_blocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("hell<a>o"), b.p("y<b>ou")))

	replace_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.p("hell<a><b>ou")))
}

// Case: Transform / replace / can delete right-leaning lopsided regions
@(test)
transform_replace_can_delete_right_leaning_lopsided_regions :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote(b.p("ab<a>c")), "<b>", b.p("def")))

	replace_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.blockquote(b.p("ab<a>")), "<b>", b.p("def")))
}

// Case: Transform / replace / can delete left-leaning lopsided regions
@(test)
transform_replace_can_delete_left_leaning_lopsided_regions :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("abc"), "<a>", b.blockquote(b.p("d<b>ef"))))

	replace_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.p("abc"), "<a>", b.blockquote(b.p("<b>ef"))))
}

// Case: Transform / replace / can overwrite text
@(test)
transform_replace_can_overwrite_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("hell<a>o y<b>ou")))
	s := source_slice(t, edit.current.schema, b.doc(b.p("<a>i k<b>")))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p("hell<a>i k<b>ou")))
}

// Case: Transform / replace / can insert text
@(test)
transform_replace_can_insert_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("hell<a><b>o")))
	s := source_slice(t, edit.current.schema, b.doc(b.p("<a>i k<b>")))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p("helli k<a><b>o")))
}

// Case: Transform / replace / can add a textblock
@(test)
transform_replace_can_add_a_textblock :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("hello<a>you")))
	s := source_slice(t, edit.current.schema, b.doc("<a>", b.p("there"), "<b>"))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p("hello"), b.p("there"), b.p("<a>you")))
}

// Case: Transform / replace / can insert while joining textblocks
@(test)
transform_replace_can_insert_while_joining_textblocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.h1("he<a>llo"), b.p("arg<b>!")))
	s := source_slice(t, edit.current.schema, b.doc(b.p("1<a>2<b>3")))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.h1("he2!")))
}

// Case: Transform / replace / will match open list items
@(test)
transform_replace_will_match_open_list_items :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.ol(b.li(b.p("one<a>")), b.li(b.p("three")))))
	s := source_slice(t, edit.current.schema, b.doc(b.ol(b.li(b.p("<a>half")), b.li(b.p("two")), "<b>")))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.ol(b.li(b.p("onehalf")), b.li(b.p("two")), b.li(b.p("three")))))
}

// Case: Transform / replace / merges blocks across deleted content
@(test)
transform_replace_merges_blocks_across_deleted_content :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("a<a>"), b.p("b"), b.p("<b>c")))

	replace_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.p("a<a><b>c")))
}

// Case: Transform / replace / can merge text down from nested nodes
@(test)
transform_replace_can_merge_text_down_from_nested_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.h1("wo<a>ah"), b.blockquote(b.p("ah<b>ha"))))

	replace_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.h1("wo<a><b>ha")))
}

// Case: Transform / replace / can merge text up into nested nodes
@(test)
transform_replace_can_merge_text_up_into_nested_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote(b.p("foo<a>bar")), b.p("middle"), b.h1("quux<b>baz")))

	replace_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.blockquote(b.p("foo<a><b>baz"))))
}

// Case: Transform / replace / will join multiple levels when possible
@(test)
transform_replace_will_join_multiple_levels_when_possible :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote(b.ul(b.li(b.p("a")), b.li(b.p("b<a>")), b.li(b.p("c")), b.li(b.p("<b>d")), b.li(b.p("e"))))))

	replace_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.blockquote(b.ul(b.li(b.p("a")), b.li(b.p("b<a><b>d")), b.li(b.p("e"))))))
}

// Case: Transform / replace / can replace a piece of text
@(test)
transform_replace_can_replace_a_piece_of_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("he<before>llo<a> w<after>orld")))
	s := source_slice(t, edit.current.schema, b.doc(b.p("<a> big<b>")))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p("he<before>llo big w<after>orld")))
}

// Case: Transform / replace / respects open empty nodes at the edges
@(test)
transform_replace_respects_open_empty_nodes_at_the_edges :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("one<a>two")))
	s := source_slice(t, edit.current.schema, b.doc(b.p("a<a>"), b.p("hello"), b.p("<b>b")))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p("one"), b.p("hello"), b.p("<a>two")))
}

// Case: Transform / replace / can completely overwrite a paragraph
@(test)
transform_replace_can_completely_overwrite_a_paragraph :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("one<a>"), b.p("t<inside>wo"), b.p("<b>three<end>")))
	s := source_slice(t, edit.current.schema, b.doc(b.p("a<a>"), b.p("TWO"), b.p("<b>b")))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p("one<a>"), b.p("TWO"), b.p("<inside>three<end>")))
}

// Case: Transform / replace / joins marks
@(test)
transform_replace_joins_marks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("foo ", b.em("bar<a>baz"), "<b> quux")))
	s := source_slice(t, edit.current.schema, b.doc(b.p("foo ", b.em("xy<a>zzy"), " foo<b>")))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p("foo ", b.em("barzzy"), " foo quux")))
}

// Case: Transform / replace / can replace text with a break
@(test)
transform_replace_can_replace_text_with_a_break :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("foo<a>b<inside>b<b>bar")))
	s := source_slice(t, edit.current.schema, b.doc(b.p("<a>", b.br(), "<b>")))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p("foo", b.br(), "<inside>bar")))
}

// Case: Transform / replace / can join different blocks
@(test)
transform_replace_can_join_different_blocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.h1("hell<a>o"), b.p("by<b>e")))

	replace_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.h1("helle")))
}

// Case: Transform / replace / can restore a list parent
@(test)
transform_replace_can_restore_a_list_parent :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.h1("hell<a>o"), "<b>"))
	s := source_slice(t, edit.current.schema, b.doc(b.ol(b.li(b.p("on<a>e")), b.li(b.p("tw<b>o")))))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.h1("helle"), b.ol(b.li(b.p("tw")))))
}

// Case: Transform / replace / can restore a list parent and join text after it
@(test)
transform_replace_can_restore_a_list_parent_and_join_text_after_it :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.h1("hell<a>o"), b.p("yo<b>u")))
	s := source_slice(t, edit.current.schema, b.doc(b.ol(b.li(b.p("on<a>e")), b.li(b.p("tw<b>o")))))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.h1("helle"), b.ol(b.li(b.p("twu")))))
}

// Case: Transform / replace / can insert into an empty block
@(test)
transform_replace_can_insert_into_an_empty_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("a"), b.p("<a>"), b.p("b")))
	s := source_slice(t, edit.current.schema, b.doc(b.p("x<a>y<b>z")))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p("a"), b.p("y<a>"), b.p("b")))
}

// Case: Transform / replace / doesn't change the nesting of blocks after the selection
@(test)
transform_replace_doesn_t_change_the_nesting_of_blocks_after_the_selection :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("one<a>"), b.p("two"), b.p("three")))
	s := source_slice(t, edit.current.schema, b.doc(b.p("outside<a>"), b.blockquote(b.p("inside<b>"))))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p("one"), b.blockquote(b.p("inside")), b.p("two"), b.p("three")))
}

// Case: Transform / replace / can close a parent node
@(test)
transform_replace_can_close_a_parent_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote(b.p("b<a>c"), b.p("d<b>e"), b.p("f"))))
	s := source_slice(t, edit.current.schema, b.doc(b.blockquote(b.p("x<a>y")), b.p("after"), "<b>"))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.blockquote(b.p("b<a>y")), b.p("after"), b.blockquote(b.p("<b>e"), b.p("f"))))
}

// Case: Transform / replace / accepts lopsided regions
@(test)
transform_replace_accepts_lopsided_regions :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote(b.p("b<a>c"), b.p("d<b>e"), b.p("f"))))
	s := source_slice(t, edit.current.schema, b.doc(b.blockquote(b.p("x<a>y")), b.p("z<b>")))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.blockquote(b.p("b<a>y")), b.p("z<b>e"), b.blockquote(b.p("f"))))
}

// Case: Transform / replace / can close nested parent nodes
@(test)
transform_replace_can_close_nested_parent_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote(b.blockquote(b.p("one"), b.p("tw<a>o"), b.p("t<b>hree<3>"), b.p("four<4>")))))
	s := source_slice(t, edit.current.schema, b.doc(b.ol(b.li(b.p("hello<a>world")), b.li(b.p("bye"))), b.p("ne<b>xt")))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.blockquote(b.blockquote(b.p("one"), b.p("tw<a>world"), b.ol(b.li(b.p("bye"))), b.p("ne<b>hree<3>"), b.p("four<4>")))))
}

// Case: Transform / replace / will close open nodes to the right
@(test)
transform_replace_will_close_open_nodes_to_the_right :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("x"), "<a>"))
	s := source_slice(t, edit.current.schema, b.doc("<a>", b.ul(b.li(b.p("a")), b.li("<b>", b.p("b")))))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p("x"), b.ul(b.li(b.p("a")), b.li(b.p())), "<a>"))
}

// Case: Transform / replace / can delete the whole document
@(test)
transform_replace_can_delete_the_whole_document :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc("<a>", b.h1("hi"), b.p("you"), "<b>"))

	replace_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.p()))
}

// Case: Transform / replace / preserves an empty parent to the left
@(test)
transform_replace_preserves_an_empty_parent_to_the_left :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote("<a>", b.p("hi")), b.p("b<b>x")))
	s := source_slice(t, edit.current.schema, b.doc(b.p("<a>hi<b>")))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.blockquote(b.p("hix"))))
}

// Case: Transform / replace / drops an empty parent to the right
@(test)
transform_replace_drops_an_empty_parent_to_the_right :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("x<a>hi"), b.blockquote(b.p("yy"), "<b>"), b.p("c")))
	s := source_slice(t, edit.current.schema, b.doc(b.p("<a>hi<b>")))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p("xhi"), b.p("c")))
}

// Case: Transform / replace / drops an empty node at the start of the slice
@(test)
transform_replace_drops_an_empty_node_at_the_start_of_the_slice :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>x")))
	s := source_slice(t, edit.current.schema, b.doc(b.blockquote(b.p("hi"), "<a>"), b.p("b<b>")))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p(), b.p("bx")))
}

// Case: Transform / replace / drops an empty node at the end of the slice
@(test)
transform_replace_drops_an_empty_node_at_the_end_of_the_slice :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>x")))
	s := source_slice(t, edit.current.schema, b.doc(b.p("b<a>"), b.blockquote("<b>", b.p("hi"))))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p(), b.blockquote(b.p()), b.p("x")))
}

// Case: Transform / replace / doesn't drop content when things only fit at the top level
@(test)
transform_replace_doesn_t_drop_content_when_things_only_fit_at_the_top_level :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("foo"), "<a>", b.p("bar<b>")))
	s := source_slice(t, edit.current.schema, b.ol(b.li(b.p("<a>a")), b.li(b.p("b<b>"))))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p("foo"), b.p("a"), b.ol(b.li(b.p("b")))))
}

// Case: Transform / replace / preserves openEnd when top isn't placed
@(test)
transform_replace_preserves_open_end_when_top_isn_t_placed :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.ul(b.li(b.p("ab<a>cd")), b.li(b.p("ef<b>gh")))))
	source := b.document(t, edit.current.schema, b.doc(b.ul(b.li(b.p("ABCD")), b.li(b.p("EFGH")))))

	replace_tagged(t, &edit, model.slice_between(edit.current.schema, source, 5, 13, true))

	expect_transform(t, edit, b.doc(b.ul(b.li(b.p("abCD")), b.li(b.p("EFgh")))))
}

// Case: Transform / replace / will auto-close a list item when it fits in a list
@(test)
transform_replace_will_auto_close_a_list_item_when_it_fits_in_a_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.ul(b.li(b.p("foo")), "<a>", b.li(b.p("bar")))))
	s := source_slice(t, edit.current.schema, b.ul(b.li(b.p("a<a>bc")), b.li(b.p("de<b>f"))))

	replace_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.ul(b.li(b.p("foo")), b.li(b.p("bc")), b.li(b.p("de")), b.li(b.p("bar")))))
}

// Case: Transform / replace / finds the proper openEnd value when unwrapping a deep slice
@(test)
transform_replace_finds_the_proper_open_end_value_when_unwrapping_a_deep_slice :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc("<a>", b.p(), "<b>"))
	source := b.document(t, edit.current.schema, b.doc(b.blockquote(b.blockquote(b.blockquote(b.p("hi"))))))

	replace_tagged(t, &edit, model.slice_between(edit.current.schema, source, 3, 6, true))

	expect_transform(t, edit, b.doc(b.p("hi")))
}

// Case: Transform / replace / does nothing when given an unfittable slice
@(test)
transform_replace_does_nothing_when_given_an_unfittable_slice :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	input := b.p("<a>x")
	from, to := replacement_range(t, input)
	s := model.Slice{content = {b.blockquote().nodes[0], b.hr().nodes[0]}}
	result, step, ok := tx.replace_in_node(b.schema(t), input.nodes[0], from, to, s)
	if !testing.expect(t, ok) { return }
	if !testing.expect(t, step == nil) { return }
	testing.expect(t, b.equal_nodes({result}, b.p("x").nodes))
	// With no steps, neither inversion nor JSON replay advances its starting document.
	undone, replayed := result, input.nodes[0]
	testing.expect(t, b.equal_nodes({undone}, input.nodes), "inverse document")
	testing.expect(t, b.equal_nodes({result}, {replayed}), "serialized step replay")
}

// Case: Transform / replace / preserves marks on block nodes
@(test)
transform_replace_preserves_marks_on_block_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := with_nodes(t, {name = "doc", content = "block+"})
	left := checked_fixture_node(t, schema, "paragraph", b.text("hey").nodes, {schema_mark(t, schema, "em")})
	right := checked_fixture_node(t, schema, "paragraph", b.text("ok").nodes, {schema_mark(t, schema, "strong")})
	input := checked_fixture_node(t, schema, "doc", {left.nodes[0], right.nodes[0]})
	edit := custom_transform(t, schema, input)
	replace(t, &edit.tr, 2, 7, model.slice_between(schema, edit.before.doc, 2, 7))

	expect_result(t, edit, input)
}

// Case: Transform / replace / preserves marks on open slice block nodes
@(test)
transform_replace_preserves_marks_on_open_slice_block_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := with_nodes(t, {name = "doc", content = "block+"})
	left := checked_fixture_node(t, schema, "paragraph", b.text("a").nodes)
	edit := custom_transform(t, schema, checked_fixture_node(t, schema, "doc", left.nodes))
	right := checked_fixture_node(t, schema, "paragraph", b.text("b").nodes, {schema_mark(t, schema, "em")})
	source := b.document(t, schema, checked_fixture_node(t, schema, "doc", right.nodes))
	replace(t, &edit.tr, 3, 3, model.slice_between(schema, source, 1, 3))
	children := model.to_node(schema, edit.current.doc).content
	if testing.expect_value(t, len(children), 2) { testing.expect_value(t, len(children[1].marks), 1) }
}

// Case: Transform / replace / can unwrap a paragraph when replacing into a strict schema
@(test)
transform_replace_can_unwrap_a_paragraph_when_replacing_into_a_strict_schema :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := heading_body_schema(t)
	edit := custom_transform(t, schema, b.doc(b.h1("Head"), body(b.p("Content"))))
	s := model.slice_between(schema, edit.before.doc, 7, 16)
	replace(t, &edit.tr, 0, model.document_size(edit.before.doc), s)

	expect_result(t, edit, b.doc(b.h1("Content"), body(b.p())))
}

// Case: Transform / replace / can unwrap a body after a placed node
@(test)
transform_replace_can_unwrap_a_body_after_a_placed_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := heading_body_schema(t)
	edit := custom_transform(t, schema, b.doc(b.h1("Head"), body(b.p("Content"))))
	s := model.slice_between(schema, edit.before.doc, 0, model.document_size(edit.before.doc))
	replace(t, &edit.tr, 7, 7, s)

	expect_result(t, edit, b.doc(b.h1("Head"), body(b.h1("Head"), b.p("Content"), b.p("Content"))))
}

// Case: Transform / replace / can wrap a paragraph in a body, even when it's not the first node
@(test)
transform_replace_can_wrap_a_paragraph_in_a_body_even_when_it_s_not_the_first_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := heading_body_schema(t)
	edit := custom_transform(t, schema, b.doc(b.h1("Head"), body(b.p("One"), b.p("Two"))))
	s := model.slice_between(schema, edit.before.doc, 8, 16)
	replace(t, &edit.tr, 0, model.document_size(edit.before.doc), s)

	expect_result(t, edit, b.doc(b.h1("One"), body(b.p("Two"))))
}

// Case: Transform / replace / can split a fragment and place its children in different parents
@(test)
transform_replace_can_split_a_fragment_and_place_its_children_in_different_parents :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := heading_body_schema(t)
	edit := custom_transform(t, schema, b.doc(b.h1("Head"), body(b.h1("One"), b.p("Two"))))
	s := model.slice_between(schema, edit.before.doc, 7, 17)
	replace(t, &edit.tr, 0, model.document_size(edit.before.doc), s)

	expect_result(t, edit, b.doc(b.h1("One"), body(b.p("Two"))))
}

// Case: Transform / replace / will insert filler nodes before a node when necessary
@(test)
transform_replace_will_insert_filler_nodes_before_a_node_when_necessary :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := heading_body_schema(t)
	edit := custom_transform(t, schema, b.doc(b.h1("Head"), body(b.p("One"))))
	s := model.slice_between(schema, edit.before.doc, 6, model.document_size(edit.before.doc))
	replace(t, &edit.tr, 0, model.document_size(edit.before.doc), s)

	expect_result(t, edit, b.doc(b.h1(), body(b.p("One"))))
}

// Case: Transform / replace / doesn't fail when moving text would solve an unsatisfied content constraint
@(test)
transform_replace_doesn_t_fail_when_moving_text_would_solve_an_unsatisfied_content_constraint :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := optional_title_schema(t)
	heading := checked_fixture_node(t, schema, "title", b.text("hi").nodes)
	edit := custom_transform(t, schema, checked_fixture_node(t, schema, "doc", heading.nodes))
	one := checked_fixture_node(t, schema, "paragraph", b.text("one").nodes)
	two := checked_fixture_node(t, schema, "paragraph", b.text("two").nodes)
	first := checked_fixture_node(t, schema, "list_item", one.nodes)
	second := checked_fixture_node(t, schema, "list_item", two.nodes)
	source := checked_fixture_node(t, schema, "bullet_list", {first.nodes[0], second.nodes[0]})
	s, sliced := model.slice_node(schema, source.nodes[0], 2, 12)
	if !testing.expect(t, sliced) { return }
	replace(t, &edit.tr, 1, 1, s)
	testing.expect(t, len(edit.steps) > 0)
}

// Case: Transform / replace / doesn't fail when pasting a half-open slice with a title and a code block into an empty title
@(test)
transform_replace_doesn_t_fail_when_pasting_a_half_open_slice_with_a_title_and_a_code_block_into_an_empty_title :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := optional_title_schema(t)
	empty := checked_fixture_node(t, schema, "title", nil)
	edit := custom_transform(t, schema, checked_fixture_node(t, schema, "doc", empty.nodes))
	donor_title := checked_fixture_node(t, schema, "title", b.text("title").nodes)
	code := checked_fixture_node(t, schema, "code_block", b.text("two").nodes)
	source := b.document(t, schema, checked_fixture_node(t, schema, "doc", {donor_title.nodes[0], code.nodes[0]}))
	s := model.slice_between(schema, source, 1, model.document_size(source))
	replace(t, &edit.tr, 1, 1, s)
	testing.expect(t, len(edit.steps) > 0)
}

// Case: Transform / replace / doesn't fail when pasting a half-open slice with a heading and a code block into an empty title
@(test)
transform_replace_doesn_t_fail_when_pasting_a_half_open_slice_with_a_heading_and_a_code_block_into_an_empty_title :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := optional_title_schema(t)
	empty := checked_fixture_node(t, schema, "title", nil)
	edit := custom_transform(t, schema, checked_fixture_node(t, schema, "doc", empty.nodes))
	heading, err := model.create_node_checked(schema, "heading", {"level" = 1}, b.text("heading").nodes)
	if !testing.expect(t, model.is_ok(err), model.error_message(err)) { return }
	code := checked_fixture_node(t, schema, "code_block", b.text("code").nodes)
	source := b.document(t, schema, checked_fixture_node(t, schema, "doc", {heading, code.nodes[0]}))
	s := model.slice_between(schema, source, 1, model.document_size(source))
	replace(t, &edit.tr, 1, 1, s)
	testing.expect(t, len(edit.steps) > 0)
}

// Case: Transform / replace / can handle replacing in nodes with fixed content
@(test)
transform_replace_can_handle_replacing_in_nodes_with_fixed_content :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.compile(t, {{name = "doc", content = "block+"}, {name = "a", content = "inline*"},
		{name = "b", content = "inline*"}, {name = "block", content = "a b"}, {name = "text", group = "inline", flags = {.Inline}}})
	a := checked_fixture_node(t, schema, "a", b.text("aa").nodes)
	right := checked_fixture_node(t, schema, "b", b.text("bb").nodes)
	block := checked_fixture_node(t, schema, "block", {a.nodes[0], right.nodes[0]})
	input := checked_fixture_node(t, schema, "doc", block.nodes)
	edit := custom_transform(t, schema, input)
	to := model.document_size(edit.before.doc)
	replace(t, &edit.tr, 3, to, model.slice_between(schema, edit.before.doc, 3, to))

	expect_result(t, edit, input)
}

// Case: Transform / replace / keeps isolating nodes together
@(test)
transform_replace_keeps_isolating_nodes_together :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := append_node_specs(t, {name = "iso", group = "block", content = "block+", flags = {.Isolating}})
	one := checked_fixture_node(t, schema, "paragraph", b.text("one").nodes)
	input := checked_fixture_node(t, schema, "doc", one.nodes)
	two := checked_fixture_node(t, schema, "paragraph", b.text("two").nodes)
	iso := checked_fixture_node(t, schema, "iso", two.nodes)
	edit := custom_transform(t, schema, input)
	replace(t, &edit.tr, 2, 3, {content = iso.nodes, open_start = 2, open_end = 0})
	left := checked_fixture_node(t, schema, "paragraph", b.text("o").nodes)
	right := checked_fixture_node(t, schema, "paragraph", b.text("e").nodes)
	want_iso := checked_fixture_node(t, schema, "iso", two.nodes)

	expect_result(t, edit, checked_fixture_node(t, schema, "doc", {left.nodes[0], want_iso.nodes[0], right.nodes[0]}))
	edit = custom_transform(t, schema, input)
	replace(t, &edit.tr, 2, 3, {content = iso.nodes, open_start = 2, open_end = 2})
	joined := checked_fixture_node(t, schema, "paragraph", b.text("otwoe").nodes)

	expect_result(t, edit, checked_fixture_node(t, schema, "doc", joined.nodes))
}

// Case: Transform / replace / won't try to open a leaf node
@(test)
transform_replace_won_t_try_to_open_a_leaf_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.compile(t, {{name = "doc", content = "block"}, {name = "paragraph", content = "inline*", group = "block"},
		{name = "text", group = "inline", flags = {.Inline}}})
	empty := checked_fixture_node(t, schema, "paragraph", nil)
	input := checked_fixture_node(t, schema, "doc", empty.nodes)
	edit := custom_transform(t, schema, input)
	donor := checked_fixture_node(t, schema, "paragraph", nil)
	replace(t, &edit.tr, 1, 1, {content = {donor.nodes[0], b.text("xy").nodes[0]}})
	if !testing.expect(t, len(edit.steps) > 0, "the first step must have a before-document") { return }
	testing.expect(t, b.equal_nodes({model.to_node(schema, edit.current.doc)}, {model.to_node(schema, edit.before.doc)}))
}

// Case: Transform / replace / can extend the fitting frontier with nodes open at both sides
@(test)
transform_replace_can_extend_the_fitting_frontier_with_nodes_open_at_both_sides :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := b.compile(t, {{name = "doc", content = "header+"}, {name = "header", content = "title summary?"},
		{name = "title", content = "inline*"}, {name = "summary", content = "inline*"}, {name = "text", group = "inline", flags = {.Inline}}})
	heading := checked_fixture_node(t, schema, "title", nil)
	summary := checked_fixture_node(t, schema, "summary", nil)
	header := checked_fixture_node(t, schema, "header", {heading.nodes[0], summary.nodes[0]})
	input := checked_fixture_node(t, schema, "doc", header.nodes)
	edit := custom_transform(t, schema, input)
	replace(t, &edit.tr, 4, 4, model.slice_between(schema, edit.before.doc, 2, 4, true))
	first := input.nodes[0].content[0]

	expect_result(t, edit, checked_fixture_node(t, schema, "doc", {first, first}))
}

heading_body_schema :: proc(t: ^testing.T) -> model.Schema {
	return append_node_specs(t, {name = "doc", content = "heading body", flags = {.No_Marks}}, {name = "body", content = "block+"})
}

optional_title_schema :: proc(t: ^testing.T) -> model.Schema {
	return append_node_specs(t, {name = "title", content = "text*"}, {name = "doc", content = "title? block*"})
}
