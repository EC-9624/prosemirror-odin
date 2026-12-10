#+feature dynamic-literals
package schema_list_tests

import "pm:schema_list"
import b "../builders"
import "core:testing"

// Upstream: schema-list/test/test-commands.ts

// Leave omitted input attributes to the schema. Expected trees below spell
// out the resulting attribute values independently.
ordered :: proc(items: ..b.Child) -> b.Fragment {
	return b.node("ordered_list", nil, ..items)
}
task :: proc(items: ..b.Child) -> b.Fragment {
	return b.node("task_item", nil, ..items)
}

// Case: wrapInList / can wrap a paragraph
@(test)
wrap_in_list_can_wrap_a_paragraph :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("<a>foo")))

	handled := schema_list.wrap_blocks(&tr, "bullet_list")

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("foo")))))
}

// Case: wrapInList / can wrap a nested paragraph
@(test)
wrap_in_list_can_wrap_a_nested_paragraph :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.blockquote(b.p("<a>foo"))))

	handled := schema_list.wrap_blocks(&tr, "ordered_list")

	b.expect_command(t, tr, handled, b.doc(b.blockquote(b.ol(b.li(b.p("foo"))))))
}

// Case: wrapInList / can wrap multiple paragraphs
@(test)
wrap_in_list_can_wrap_multiple_paragraphs :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("foo"), b.p("ba<a>r"), b.p("ba<b>z")))

	handled := schema_list.wrap_blocks(&tr, "bullet_list")

	b.expect_command(t, tr, handled, b.doc(b.p("foo"), b.ul(b.li(b.p("bar")), b.li(b.p("baz")))))
}

// Case: wrapInList / doesn't wrap the first paragraph in a list item
@(test)
wrap_in_list_doesn_t_wrap_the_first_paragraph_in_a_list_item :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("<a>foo")))))

	handled := schema_list.wrap_blocks(&tr, "bullet_list")

	b.expect_command(t, tr, handled, {})
}

// Case: wrapInList / doesn't wrap the first para in a different type of list item
@(test)
wrap_in_list_doesn_t_wrap_the_first_para_in_a_different_type_of_list_item :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(ordered(b.li(b.p("<a>foo")))))

	handled := schema_list.wrap_blocks(&tr, "ordered_list")

	b.expect_command(t, tr, handled, {})
}

// Case: wrapInList / does wrap the second paragraph in a list item
@(test)
wrap_in_list_does_wrap_the_second_paragraph_in_a_list_item :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("foo"), b.p("<a>bar")))))

	handled := schema_list.wrap_blocks(&tr, "bullet_list")

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("foo"), b.ul(b.li(b.p("bar")))))))
}

// Case: wrapInList / joins with the list item above when wrapping its first paragraph
@(test)
wrap_in_list_joins_with_the_list_item_above_when_wrapping_its_first_paragraph :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("foo")), b.li(b.p("<a>bar")), b.li(b.p("baz")))))

	handled := schema_list.wrap_blocks(&tr, "ordered_list")

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("foo"), b.ol(b.li(b.p("bar")))), b.li(b.p("baz")))))
}

// Case: wrapInList / only splits items where valid
@(test)
wrap_in_list_only_splits_items_where_valid :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("<a>one"), ordered(b.li("two")), b.p("three<b>")))

	handled := schema_list.wrap_blocks(&tr, "ordered_list")

	b.expect_command(t, tr, handled, b.doc(b.ol(b.li(b.p("one"), b.ol(b.li("two"))), b.li(b.p("three")))))
}

// Case: wrapInList / can wrap lists that may start with lists
@(test)
wrap_in_list_can_wrap_lists_that_may_start_with_lists :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t, list_item_content = "block+"),
		b.doc(b.ul(b.li(b.p("one<a>")), b.li(b.p("two<b>")))),
	)

	handled := schema_list.wrap_blocks(&tr, "bullet_list")

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.ul(b.li(b.p("one")), b.li(b.p("two")))))))
}

// Case: splitListItem / has no effect outside of a list
@(test)
split_list_item_has_no_effect_outside_of_a_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("foo<a>bar")))

	handled := schema_list.split_list_item(&tr, {"list_item"})

	b.expect_command(t, tr, handled, {})
}

// Case: splitListItem / has no effect on the top level
@(test)
split_list_item_has_no_effect_on_the_top_level :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc("<a>", b.p("foobar")))

	handled := schema_list.split_list_item(&tr, {"list_item"})

	b.expect_command(t, tr, handled, {})
}

// Case: splitListItem / can split a list item
@(test)
split_list_item_can_split_a_list_item :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("foo<a>bar")))))

	handled := schema_list.split_list_item(&tr, {"list_item"})

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("foo")), b.li(b.p("bar")))))
}

// Case: splitListItem / can split a list item at the end
@(test)
split_list_item_can_split_a_list_item_at_the_end :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("foobar<a>")))))

	handled := schema_list.split_list_item(&tr, {"list_item"})

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("foobar")), b.li(b.p()))))
}

// Case: splitListItem / deletes selected content
@(test)
split_list_item_deletes_selected_content :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("foo<a>ba<b>r")))))

	handled := schema_list.split_list_item(&tr, {"list_item"})

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("foo")), b.li(b.p("r")))))
}

// Case: splitListItem / splits when lifting from a nested list
@(test)
split_list_item_splits_when_lifting_from_a_nested_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.ul(b.li(b.p("a"), b.ul(b.li(b.p("b")), b.li(b.p("<a>"))))), b.p("x")),
	)

	handled := schema_list.split_list_item(&tr, {"list_item"})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.ul(b.li(b.p("a"), b.ul(b.li(b.p("b")))), b.li(b.p("<a>"))), b.p("x")),
	)
}

// Case: splitListItem / can lift from a continued nested list item
@(test)
split_list_item_can_lift_from_a_continued_nested_list_item :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.ul(b.li(b.p("a"), b.ul(b.li(b.p("b")), b.li(b.p("ok"), b.p("<a>"))))), b.p("x")),
	)

	handled := schema_list.split_list_item(&tr, {"list_item"})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.ul(b.li(b.p("a"), b.ul(b.li(b.p("b")), b.li(b.p("ok")))), b.li(b.p("<a>"))), b.p("x")),
	)
}

// Case: splitListItem / correctly lifts an entirely empty sublist
@(test)
split_list_item_correctly_lifts_an_entirely_empty_sublist :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("one"), b.ul(b.li(b.p("<a>"))), b.p("two")))))

	handled := schema_list.split_list_item(&tr, {"list_item"})

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("one")), b.li(b.p("<a>")), b.li(b.p("two")))))
}

// Case: liftListItem / can lift from a nested list
@(test)
lift_list_item_can_lift_from_a_nested_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.ul(b.li(b.p("hello"), b.ul(b.li(b.p("o<a><b>ne")), b.li(b.p("two")))))),
	)

	handled := schema_list.lift_list_item(&tr, {"list_item"})

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("hello")), b.li(b.p("one"), b.ul(b.li(b.p("two")))))))
}

// Case: liftListItem / can lift two items from a nested list
@(test)
lift_list_item_can_lift_two_items_from_a_nested_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.ul(b.li(b.p("hello"), b.ul(b.li(b.p("o<a>ne")), b.li(b.p("two<b>")))))),
	)

	handled := schema_list.lift_list_item(&tr, {"list_item"})

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("hello")), b.li(b.p("one")), b.li(b.p("two")))))
}

// Case: liftListItem / can lift two items from a nested three-item list
@(test)
lift_list_item_can_lift_two_items_from_a_nested_three_item_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.ul(b.li(b.p("hello"), b.ul(b.li(b.p("o<a>ne")), b.li(b.p("two<b>")), b.li(b.p("three")))))),
	)

	handled := schema_list.lift_list_item(&tr, {"list_item"})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.ul(b.li(b.p("hello")), b.li(b.p("one")), b.li(b.p("two"), b.ul(b.li(b.p("three")))))),
	)
}

// Case: liftListItem / can lift an item out of a list
@(test)
lift_list_item_can_lift_an_item_out_of_a_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("a"), b.ul(b.li(b.p("b<a>"))), b.p("c")))

	handled := schema_list.lift_list_item(&tr, {"list_item"})

	b.expect_command(t, tr, handled, b.doc(b.p("a"), b.p("b"), b.p("c")))
}

// Case: liftListItem / can lift two items out of a list
@(test)
lift_list_item_can_lift_two_items_out_of_a_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.p("a"), b.ul(b.li(b.p("b<a>")), b.li(b.p("c<b>"))), b.p("d")))

	handled := schema_list.lift_list_item(&tr, {"list_item"})

	b.expect_command(t, tr, handled, b.doc(b.p("a"), b.p("b"), b.p("c"), b.p("d")))
}

// Case: liftListItem / can lift three items from the middle of a list
@(test)
lift_list_item_can_lift_three_items_from_the_middle_of_a_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.ul(b.li(b.p("a")), b.li(b.p("b<a>")), b.li(b.p("c")), b.li(b.p("d<b>")), b.li(b.p("e")))),
	)

	handled := schema_list.lift_list_item(&tr, {"list_item"})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.ul(b.li(b.p("a"))), b.p("b"), b.p("c"), b.p("d"), b.ul(b.li(b.p("e")))),
	)
}

// Case: liftListItem / can lift the first item from a list
@(test)
lift_list_item_can_lift_the_first_item_from_a_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("a<a>")), b.li(b.p("b")), b.li(b.p("c")))))

	handled := schema_list.lift_list_item(&tr, {"list_item"})

	b.expect_command(t, tr, handled, b.doc(b.p("a"), b.ul(b.li(b.p("b")), b.li(b.p("c")))))
}

// Case: liftListItem / can lift the last item from a list
@(test)
lift_list_item_can_lift_the_last_item_from_a_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t), b.doc(b.ul(b.li(b.p("a")), b.li(b.p("b")), b.li(b.p("c<a>")))))

	handled := schema_list.lift_list_item(&tr, {"list_item"})

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("a")), b.li(b.p("b"))), b.p("c")))
}

// Case: liftListItem / joins adjacent lists when lifting an item with subitems
@(test)
lift_list_item_joins_adjacent_lists_when_lifting_an_item_with_subitems :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(
			ordered(
				b.li(b.p("a"), ordered(b.li(b.p("<a>b<b>"), ordered(b.li(b.p("c")))), b.li(b.p("d")))),
				b.li(b.p("e")),
			),
		),
	)

	handled := schema_list.lift_list_item(&tr, {"list_item"})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.ol(b.li(b.p("a")), b.li(b.p("b"), b.ol(b.li(b.p("c")), b.li(b.p("d")))), b.li(b.p("e")))),
	)
}

// Case: liftListItem / only joins adjacent lists when lifting if their types match
@(test)
lift_list_item_only_joins_adjacent_lists_when_lifting_if_their_types_match :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(ordered(b.li(b.p("a"), b.ul(b.li(b.p("<a>b<b>"), ordered(b.li(b.p("c")))), b.li(b.p("d")))))),
	)

	handled := schema_list.lift_list_item(&tr, {"list_item"})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.ol(b.li(b.p("a")), b.li(b.p("b"), b.ol(b.li(b.p("c"))), b.ul(b.li(b.p("d")))))),
	)
}

// Case: sinkListItem / can wrap a simple item in a list
@(test)
sink_list_item_can_wrap_a_simple_item_in_a_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.ul(b.li(b.p("one")), b.li(b.p("t<a><b>wo")), b.li(b.p("three")))),
	)

	handled := schema_list.sink_list_item(&tr, {"list_item"})

	b.expect_command(t, tr, handled, b.doc(b.ul(b.li(b.p("one"), b.ul(b.li(b.p("two")))), b.li(b.p("three")))))
}

// Case: sinkListItem / won't wrap the first item in a sublist
@(test)
sink_list_item_won_t_wrap_the_first_item_in_a_sublist :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.ul(b.li(b.p("o<a><b>ne")), b.li(b.p("two")), b.li(b.p("three")))),
	)

	handled := schema_list.sink_list_item(&tr, {"list_item"})

	b.expect_command(t, tr, handled, {})
}

// Case: sinkListItem / will move an item's content into the item above
@(test)
sink_list_item_will_move_an_item_s_content_into_the_item_above :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t),
		b.doc(b.ul(b.li(b.p("one")), b.li(b.p("..."), b.ul(b.li(b.p("two")))), b.li(b.p("t<a><b>hree")))),
	)

	handled := schema_list.sink_list_item(&tr, {"list_item"})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.ul(b.li(b.p("one")), b.li(b.p("..."), b.ul(b.li(b.p("two")), b.li(b.p("three")))))),
	)
}

// Case: multiple item types / can split an item of either type
@(test)
multiple_item_types_can_split_an_item_of_either_type :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t, mixed_items = true),
		b.doc(b.ul(b.li(b.p("a")), task(b.p("foo<a>bar")))),
	)

	handled := schema_list.split_list_item(&tr, {"list_item", "task_item"})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(
			b.ul(
				b.li(b.p("a")),
				b.node("task_item", {"checked" = false}, b.p("foo")),
				b.node("task_item", {"checked" = false}, b.p("bar")),
			),
		),
	)
}

// Case: multiple item types / uses the split item's type when given attributes
@(test)
multiple_item_types_uses_the_split_item_s_type_when_given_attributes :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t, mixed_items = true),
		b.doc(b.ul(b.node("task_item", {"checked" = true}, b.p("foo<a>")))),
	)

	handled := schema_list.split_list_item(&tr, {"list_item", "task_item"}, {"checked" = false})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(
			b.ul(
				b.node("task_item", {"checked" = true}, b.p("foo")),
				b.node("task_item", {"checked" = false}, b.p()),
			),
		),
	)
}

// Case: multiple item types / splits an outer item of a different type when lifting from a nested list
@(test)
multiple_item_types_splits_an_outer_item_of_a_different_type_when_lifting_from_a_nested_list :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t, mixed_items = true),
		b.doc(b.ul(task(b.p("a"), b.ul(b.li(b.p("b")), b.li(b.p("<a>")))))),
	)

	handled := schema_list.split_list_item(&tr, {"list_item", "task_item"})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(
			b.ul(
				b.node("task_item", {"checked" = false}, b.p("a"), b.ul(b.li(b.p("b")))),
				b.node("task_item", {"checked" = false}, b.p("<a>")),
			),
		),
	)
}

// Case: multiple item types / can lift into an outer item of a different type
@(test)
multiple_item_types_can_lift_into_an_outer_item_of_a_different_type :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t, mixed_items = true),
		b.doc(b.ul(task(b.p("hello"), b.ul(b.li(b.p("wo<a>rld")))))),
	)

	handled := schema_list.lift_list_item(&tr, {"list_item", "task_item"})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.ul(b.node("task_item", {"checked" = false}, b.p("hello")), b.li(b.p("world")))),
	)
}

// Case: multiple item types / keeps item types when lifting an item with siblings after it
@(test)
multiple_item_types_keeps_item_types_when_lifting_an_item_with_siblings_after_it :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t, mixed_items = true),
		b.doc(b.ul(task(b.p("a"), b.ul(b.li(b.p("<a>b")), task(b.p("c")))))),
	)

	handled := schema_list.lift_list_item(&tr, {"list_item", "task_item"})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(
			b.ul(
				b.node("task_item", {"checked" = false}, b.p("a")),
				b.li(b.p("b"), b.ul(b.node("task_item", {"checked" = false}, b.p("c")))),
			),
		),
	)
}

// Case: multiple item types / can sink an item in a list that starts with another type
@(test)
multiple_item_types_can_sink_an_item_in_a_list_that_starts_with_another_type :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t, mixed_items = true),
		b.doc(b.ul(b.li(b.p("x")), task(b.p("y")), b.li(b.p("<a>z")))),
	)

	handled := schema_list.sink_list_item(&tr, {"list_item", "task_item"})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(b.ul(b.li(b.p("x")), b.node("task_item", {"checked" = false}, b.p("y"), b.ul(b.li(b.p("z")))))),
	)
}

// Case: multiple item types / can sink an item into a nested list of mixed types
@(test)
multiple_item_types_can_sink_an_item_into_a_nested_list_of_mixed_types :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(
		t,
		b.schema(t, mixed_items = true),
		b.doc(b.ul(task(b.p("x"), b.ul(b.li(b.p("y")))), task(b.p("<a>z")))),
	)

	handled := schema_list.sink_list_item(&tr, {"list_item", "task_item"})

	b.expect_command(
		t,
		tr,
		handled,
		b.doc(
			b.ul(
				b.node(
					"task_item",
					{"checked" = false},
					b.p("x"),
					b.ul(b.li(b.p("y")), b.node("task_item", {"checked" = false}, b.p("z"))),
				),
			),
		),
	)
}

// Case: multiple item types / ignores item types that weren't given
@(test)
multiple_item_types_ignores_item_types_that_weren_t_given :: proc(t: ^testing.T) {
	context.allocator = b.test_arena()
	tr := b.transaction(t, b.schema(t, mixed_items = true), b.doc(b.ul(task(b.p("x")), b.li(b.p("<a>y")))))

	handled := schema_list.sink_list_item(&tr, {"list_item"})

	b.expect_command(t, tr, handled, {})
}
