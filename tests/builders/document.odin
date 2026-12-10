#+feature dynamic-literals
package builders

import "pm:model"
import editor "pm:state"
import "core:slice"
import "core:strings"
import "core:testing"

// Tags in fixture text are UTF-16 offsets in the containing node's content.
// A mark contributes no position; descending into a child node contributes one.
Fragment :: struct {
	nodes: []model.Node,
	tags: map[string]int,
}
Child :: union {
	string,
	Fragment,
}

// Count fixture tags independently of the core's position resolver and maps.
utf16_size :: proc(s: string) -> int {
	size := 0
	for r in s {
		size += 2 if r > 0xffff else 1
	}
	return size
}

fixture_size :: proc(node: model.Node) -> int {
	if node.type == "text" {
		return utf16_size(node.text)
	}
	if node.leaf {
		return 1
	}
	size := 2
	for child in node.content {
		size += fixture_size(child)
	}
	return size
}

text :: proc(source: string) -> Fragment {
	result := Fragment {
		tags = make(map[string]int),
	}
	start, pos := 0, 0
	parts: [dynamic]string
	for i := 0; i < len(source); {
		if source[i] == '<' {
			end := strings.index_byte(source[i:], '>')
			assert(end > 1, "unclosed fixture position tag")
			append(&parts, source[start:i])
			pos += utf16_size(source[start:i])
			result.tags[source[i + 1:i + end]] = pos
			i += end + 1
			start = i
		} else {
			i += 1
		}
	}
	append(&parts, source[start:])
	value := strings.join(parts[:], "")
	if value != "" {
		result.nodes = slice.clone([]model.Node{{type = "text", text = value}})
	}
	return result
}

children :: proc(items: []Child) -> Fragment {
	result := Fragment {
		tags = make(map[string]int),
	}
	nodes: [dynamic]model.Node
	offset := 0
	for item in items {
		part: Fragment
		switch v in item {
		case string:
			part = text(v)
		case Fragment:
			part = v
		}
		for key, pos in part.tags {
			result.tags[key] = offset + pos
		}
		for node in part.nodes {
			offset += fixture_size(node)
			if len(nodes) > 0 && node.type == "text" {
				last := &nodes[len(nodes) - 1]
				if last.type == "text" && model.same_marks(last.marks, node.marks) {
					last.text = strings.concatenate({last.text, node.text})
					continue
				}
			}
			append(&nodes, node)
		}
	}
	result.nodes = nodes[:]
	return result
}

node :: proc(name: string, attrs: model.Attrs, items: ..Child) -> Fragment {
	content := children(items)
	for key, pos in content.tags {
		content.tags[key] = pos + 1
	}
	leaf := name == "image" || name == "hard_break" || name == "horizontal_rule"
	value := model.Node {
		type = name,
		attrs = attrs,
		content = content.nodes,
		leaf = leaf,
	}
	return {slice.clone([]model.Node{value}), content.tags}
}

// doc is the root: its opening edge does not count toward offsets.
doc :: proc(items: ..Child) -> Fragment {
	content := children(items)
	return {slice.clone([]model.Node{{type = "doc", content = content.nodes}}), content.tags}
}

p :: proc(items: ..Child) -> Fragment {
	return node("paragraph", nil, ..items)
}
pre :: proc(items: ..Child) -> Fragment {
	return node("code_block", nil, ..items)
}
blockquote :: proc(items: ..Child) -> Fragment {
	return node("blockquote", nil, ..items)
}
ul :: proc(items: ..Child) -> Fragment {
	return node("bullet_list", nil, ..items)
}
ol :: proc(items: ..Child) -> Fragment {
	return node("ordered_list", {"order" = 1}, ..items)
}
li :: proc(items: ..Child) -> Fragment {
	return node("list_item", nil, ..items)
}
h1 :: proc(items: ..Child) -> Fragment {
	return node("heading", {"level" = 1}, ..items)
}
h2 :: proc(items: ..Child) -> Fragment {
	return node("heading", {"level" = 2}, ..items)
}
hr :: proc() -> Fragment {
	return node("horizontal_rule", nil)
}
br :: proc() -> Fragment {
	return node("hard_break", nil)
}
img :: proc() -> Fragment {
	return node("image", {"src" = "img.png", "alt" = nil, "title" = nil})
}

marked :: proc(mark: model.Mark, items: []Child) -> Fragment {
	result := children(items)
	for &node in result.nodes {
		marks := make([]model.Mark, 1 + len(node.marks))
		// The test-builder schema ranks link, em, strong, code in that order,
		// independently of the order of mark wrappers in the fixture.
		rank := proc(name: string) -> int {
			switch name {
			case "link":
				return 0
			case "em":
				return 1
			case "strong":
				return 2
			}
			return 3
		}
		at := 0
		for at < len(node.marks) && rank(node.marks[at].type) < rank(mark.type) {
			at += 1
		}
		copy(marks[:at], node.marks[:at])
		marks[at] = mark
		copy(marks[at + 1:], node.marks[at:])
		node.marks = marks
	}
	return result
}
em :: proc(items: ..Child) -> Fragment {
	return marked({type = "em"}, items)
}
strong :: proc(items: ..Child) -> Fragment {
	return marked({type = "strong"}, items)
}
code :: proc(items: ..Child) -> Fragment {
	return marked({type = "code"}, items)
}
a :: proc(items: ..Child) -> Fragment {
	return marked({type = "link", attrs = {"href" = "foo", "title" = nil}}, items)
}
link :: proc(href: string, items: ..Child) -> Fragment {
	return marked({type = "link", attrs = {"href" = href, "title" = nil}}, items)
}

document :: proc(t: ^testing.T, schema: model.Schema, fixture: Fragment) -> model.Document {
	// Upstream builders intentionally allow invalid content (e.g. a list item
	// starting with text). The operation under test decides whether it fits.
	document, ok := model.from_node(schema, fixture.nodes[0], false)
	testing.expect(t, ok, "invalid fixture markup")
	return document
}

state :: proc(t: ^testing.T, schema: model.Schema, fixture: Fragment) -> editor.State {
	tr := editor.transaction({schema = schema, doc = document(t, schema, fixture)})
	if anchor, tagged := fixture.tags["a"]; !tagged {
		testing.expect(t, editor.select_near(&tr, 0))
	} else if editor.text_position(tr.current, anchor) {
		head, has_head := fixture.tags["b"]
		testing.expect(t, editor.set_selection(&tr, {anchor, head if has_head else anchor}))
	} else {
		testing.expect(t, editor.select_node(&tr, anchor))
	}
	return tr.current
}

// Start the command at the fixture's tagged selection. Keep the command and
// its expected result in the named test so the case reads in execution order.
transaction :: proc(t: ^testing.T, schema: model.Schema, fixture: Fragment) -> editor.Transaction {
	return editor.transaction(state(t, schema, fixture))
}

equal_nodes :: proc(actual, expected: []model.Node) -> bool {
	if len(actual) != len(expected) {
		return false
	}
	for node, i in actual {
		want := expected[i]
		if node.type != want.type ||
		   node.text != want.text ||
		   !model.same_attrs(node.attrs, want.attrs) ||
		   !model.same_marks(node.marks, want.marks) ||
		   !equal_nodes(node.content, want.content) {
			return false
		}
	}
	return true
}

applied :: proc(t: ^testing.T, tr: editor.Transaction) -> editor.State {
	next, ok := editor.apply_transaction(tr.before, tr)
	testing.expect(t, ok)
	return next
}
