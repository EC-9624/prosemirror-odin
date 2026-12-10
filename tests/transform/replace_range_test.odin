#+feature dynamic-literals
package transform_tests

import b "../builders"
import "core:testing"

// Upstream: transform/test/test-trans.ts

// Case: Transform / replaceRange / replaces inline content
@(test)
transform_replace_range_replaces_inline_content :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("foo<a>b<b>ar")))
	s := source_slice(t, edit.current.schema, b.p("<a>xx<b>"), parents = true)

	replace_range_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p("foo<a>xx<b>ar")))
}

// Case: Transform / replaceRange / replaces an empty paragraph with a heading
@(test)
transform_replace_range_replaces_an_empty_paragraph_with_a_heading :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>")))
	s := source_slice(t, edit.current.schema, b.doc(b.h1("<a>text<b>")), parents = true)

	replace_range_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.h1("text")))
}

// Case: Transform / replaceRange / replaces a fully selected paragraph with a heading
@(test)
transform_replace_range_replaces_a_fully_selected_paragraph_with_a_heading :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>abc<b>")))
	s := source_slice(t, edit.current.schema, b.doc(b.h1("<a>text<b>")), parents = true)

	replace_range_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.h1("text")))
}

// Case: Transform / replaceRange / recreates a list when overwriting a paragraph
@(test)
transform_replace_range_recreates_a_list_when_overwriting_a_paragraph :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>")))
	s := source_slice(t, edit.current.schema, b.doc(b.ul(b.li(b.p("<a>foobar<b>")))), parents = true)

	replace_range_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.ul(b.li(b.p("foobar")))))
}

// Case: Transform / replaceRange / drops context when it doesn't fit
@(test)
transform_replace_range_drops_context_when_it_doesn_t_fit :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.ul(b.li(b.p("<a>")), b.li(b.p("b")))))
	s := source_slice(t, edit.current.schema, b.doc(b.h1("<a>h<b>")), parents = true)

	replace_range_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.ul(b.li(b.p("h<a>")), b.li(b.p("b")))))
}

// Case: Transform / replaceRange / can replace a node when endpoints are in different children
@(test)
transform_replace_range_can_replace_a_node_when_endpoints_are_in_different_children :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("a"), b.ul(b.li(b.p("<a>b")), b.li(b.p("c"), b.blockquote(b.p("d<b>")))), b.p("e")))
	s := source_slice(t, edit.current.schema, b.doc(b.h1("<a>x<b>")), parents = true)

	replace_range_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.p("a"), b.h1("x"), b.p("e")))
}

// Case: Transform / replaceRange / keeps defining context when inserting at the start of a textblock
@(test)
transform_replace_range_keeps_defining_context_when_inserting_at_the_start_of_a_textblock :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>foo")))
	s := source_slice(t, edit.current.schema, b.doc(b.ul(b.li(b.p("<a>one")), b.li(b.p("two<b>")))), parents = true)

	replace_range_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.ul(b.li(b.p("one")), b.li(b.p("twofoo")))))
}

// Case: Transform / replaceRange / drops defining context when it matches the parent structure
@(test)
transform_replace_range_drops_defining_context_when_it_matches_the_parent_structure :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote(b.p("<a>"))))
	s := source_slice(t, edit.current.schema, b.doc(b.blockquote(b.p("<a>one<b>"))), parents = true)

	replace_range_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.blockquote(b.p("one"))))
}

// Case: Transform / replaceRange / drops defining context when it matches the parent structure in a nested context
@(test)
transform_replace_range_drops_defining_context_when_it_matches_the_parent_structure_in_a_nested_context :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.ul(b.li(b.p("list1"), b.blockquote(b.p("<a>"))))))
	s := source_slice(t, edit.current.schema, b.doc(b.blockquote(b.p("<a>one<b>"))), parents = true)

	replace_range_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.ul(b.li(b.p("list1"), b.blockquote(b.p("one"))))))
}

// Case: Transform / replaceRange / drops defining context when it matches the parent structure in a deep nested context
@(test)
transform_replace_range_drops_defining_context_when_it_matches_the_parent_structure_in_a_deep_nested_context :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.ul(b.li(b.p("list1"), b.ul(b.li(b.p("list2"), b.blockquote(b.p("<a>"))))))))
	s := source_slice(t, edit.current.schema, b.doc(b.blockquote(b.p("<a>one<b>"))), parents = true)

	replace_range_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.ul(b.li(b.p("list1"), b.ul(b.li(b.p("list2"), b.blockquote(b.p("one"))))))))
}

// Case: Transform / replaceRange / closes open nodes at the start
@(test)
transform_replace_range_closes_open_nodes_at_the_start :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc("<a>", b.p("abc"), "<b>"))
	s := source_slice(t, edit.current.schema, b.doc(b.ul(b.li("<a>")), b.p("def"), "<b>"), parents = true)

	replace_range_tagged(t, &edit, s)

	expect_transform(t, edit, b.doc(b.ul(b.li(b.p())), b.p("def")))
}

// Case: Transform / replaceRangeWith / can insert an inline node
@(test)
transform_replace_range_with_can_insert_an_inline_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("fo<a>o")))

	replace_tagged_with_node(t, &edit, b.img().nodes[0])

	expect_transform(t, edit, b.doc(b.p("fo", b.img(), "<a>o")))
}

// Case: Transform / replaceRangeWith / can replace content with an inline node
@(test)
transform_replace_range_with_can_replace_content_with_an_inline_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>fo<b>o")))

	replace_tagged_with_node(t, &edit, b.img().nodes[0])

	expect_transform(t, edit, b.doc(b.p("<a>", b.img(), "o")))
}

// Case: Transform / replaceRangeWith / can replace a block node with an inline node
@(test)
transform_replace_range_with_can_replace_a_block_node_with_an_inline_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc("<a>", b.blockquote(b.p("a")), "<b>"))

	replace_tagged_with_node(t, &edit, b.img().nodes[0])

	expect_transform(t, edit, b.doc(b.p(b.img())))
}

// Case: Transform / replaceRangeWith / can replace a block node with a block node
@(test)
transform_replace_range_with_can_replace_a_block_node_with_a_block_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc("<a>", b.blockquote(b.p("a")), "<b>"))

	replace_tagged_with_node(t, &edit, b.hr().nodes[0])

	expect_transform(t, edit, b.doc(b.hr()))
}

// Case: Transform / replaceRangeWith / can insert a block quote in the middle of text
@(test)
transform_replace_range_with_can_insert_a_block_quote_in_the_middle_of_text :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("foo<a>bar")))

	replace_tagged_with_node(t, &edit, b.hr().nodes[0])

	expect_transform(t, edit, b.doc(b.p("foo"), b.hr(), b.p("bar")))
}

// Case: Transform / replaceRangeWith / can replace empty parents with a block node
@(test)
transform_replace_range_with_can_replace_empty_parents_with_a_block_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote(b.p("<a>"))))

	replace_tagged_with_node(t, &edit, b.hr().nodes[0])

	expect_transform(t, edit, b.doc(b.blockquote(b.hr())))
}

// Case: Transform / replaceRangeWith / can move an inserted block forward out of parent nodes
@(test)
transform_replace_range_with_can_move_an_inserted_block_forward_out_of_parent_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.h1("foo<a>")))

	replace_tagged_with_node(t, &edit, b.hr().nodes[0])

	expect_transform(t, edit, b.doc(b.h1("foo"), b.hr()))
}

// Case: Transform / replaceRangeWith / can move an inserted block backward out of parent nodes
@(test)
transform_replace_range_with_can_move_an_inserted_block_backward_out_of_parent_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("a"), b.blockquote(b.p("<a>b"))))

	replace_tagged_with_node(t, &edit, b.hr().nodes[0])

	expect_transform(t, edit, b.doc(b.p("a"), b.blockquote(b.hr(), b.p("b"))))
}

// Case: Transform / deleteRange / deletes the given range
@(test)
transform_delete_range_deletes_the_given_range :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("fo<a>o"), b.p("b<b>ar")))

	replace_range_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.p("fo<a><b>ar")))
}

// Case: Transform / deleteRange / deletes empty parent nodes
@(test)
transform_delete_range_deletes_empty_parent_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote(b.ul(b.li("<a>", b.p("foo"), "<b>")), b.p("x"))))

	replace_range_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.blockquote("<a><b>", b.p("x"))))
}

// Case: Transform / deleteRange / doesn't delete parent nodes that can be empty
@(test)
transform_delete_range_doesn_t_delete_parent_nodes_that_can_be_empty :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a>foo<b>")))

	replace_range_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.p("<a><b>")))
}

// Case: Transform / deleteRange / is okay with deleting empty ranges
@(test)
transform_delete_range_is_okay_with_deleting_empty_ranges :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("<a><b>")))

	replace_range_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.p("<a><b>")))
}

// Case: Transform / deleteRange / will delete a whole covered node even if selection ends are in different nodes
@(test)
transform_delete_range_will_delete_a_whole_covered_node_even_if_selection_ends_are_in_different_nodes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.ul(b.li(b.p("<a>foo")), b.li(b.p("bar<b>"))), b.p("hi")))

	replace_range_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.p("hi")))
}

// Case: Transform / deleteRange / leaves wrapping textblock when deleting all text in it
@(test)
transform_delete_range_leaves_wrapping_textblock_when_deleting_all_text_in_it :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("a"), b.p("<a>b<b>")))

	replace_range_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.p("a"), b.p()))
}

// Case: Transform / deleteRange / expands to cover the whole parent node
@(test)
transform_delete_range_expands_to_cover_the_whole_parent_node :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("a"), b.blockquote(b.blockquote(b.p("<a>foo")), b.p("bar<b>")), b.p("b")))

	replace_range_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.p("a"), b.p("b")))
}

// Case: Transform / deleteRange / expands to cover the whole document
@(test)
transform_delete_range_expands_to_cover_the_whole_document :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.h1("<a>foo"), b.p("bar"), b.blockquote(b.p("baz<b>"))))

	replace_range_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.p()))
}

// Case: Transform / deleteRange / doesn't expand beyond same-depth textblocks
@(test)
transform_delete_range_doesn_t_expand_beyond_same_depth_textblocks :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.h1("<a>foo"), b.p("bar"), b.p("baz<b>")))

	replace_range_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.h1()))
}

// Case: Transform / deleteRange / deletes the open token when deleting from start to past end of block
@(test)
transform_delete_range_deletes_the_open_token_when_deleting_from_start_to_past_end_of_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.h1("<a>foo"), b.p("b<b>ar")))

	replace_range_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.p("ar")))
}

// Case: Transform / deleteRange / doesn't delete the open token when the range end is at end of its own block
@(test)
transform_delete_range_doesn_t_delete_the_open_token_when_the_range_end_is_at_end_of_its_own_block :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.p("one"), b.h1("<a>two"), b.blockquote(b.p("three<b>")), b.p("four")))

	replace_range_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.p("one"), b.h1(), b.p("four")))
}

// Case: Transform / deleteRange / doesn't break text-joining by inappropriate expansion
@(test)
transform_delete_range_doesn_t_break_text_joining_by_inappropriate_expansion :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.ol(b.li(b.p("<a>One"), b.ol(b.li(b.p("Tw<b>o")))))))

	replace_range_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.ol(b.li(b.p("o")))))
}

// Case: Transform / deleteRange / will delete entire blocks when deleting from the start of one textblock to another
@(test)
transform_delete_range_will_delete_entire_blocks_when_deleting_from_the_start_of_one_textblock_to_another :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	edit := transform(t, b.doc(b.blockquote(b.ol(b.li(b.p("a")), b.li(b.p("<a>b")), b.li(b.p("c")))), b.p("x"), b.p("<b>y")))

	replace_range_tagged(t, &edit, {})

	expect_transform(t, edit, b.doc(b.blockquote(b.ol(b.li(b.p("a")))), b.p("y")))
}

// Case: Transform / replaceRange / keeps defining context when it doesn't matches the parent markup
@(test)
transform_replace_range_keeps_defining_context_when_it_doesn_t_matches_the_parent_markup :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	schema := with_nodes(t, {name = "blockquote", group = "block", content = "block+", flags = {.Defining_Content, .No_Marks},
		default_attrs = {"color" = "black"}})
	source := b.doc(colored("#100", b.p("<a>b1")), colored("#200", b.p("b2<b>")))
	first := colored("#300", b.p("b3"))
	before := b.doc(first, colored("#400", b.p("<a>")))
	after := b.doc(first, colored("#100", b.p("b1")), colored("#200", b.p("b2")))
	edit := custom_transform(t, schema, before)

	replace_range_tagged(t, &edit, source_slice(t, schema, source, parents = true))

	expect_transform(t, edit, after)
	before2 := colored("#500", b.p("b5"), first, colored("#400", b.p("<a>")))
	after2 := colored("#500", b.p("b5"), first, colored("#100", b.p("b1")), colored("#200", b.p("b2")))
	edit = custom_transform(t, schema, b.doc(before2))

	replace_range_tagged(t, &edit, source_slice(t, schema, source, parents = true))

	expect_transform(t, edit, b.doc(after2))
	edit = custom_transform(t, schema, b.doc(colored("#600", b.p("b6"), before2)))

	replace_range_tagged(t, &edit, source_slice(t, schema, source, parents = true))

	expect_transform(t, edit, b.doc(colored("#600", b.p("b6"), after2)))
}
