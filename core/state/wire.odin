package state

import "../model"
import "core:encoding/json"
import "core:io"
import "core:strings"

Wire_Selection :: struct {
	type: string,
	anchor, head: Maybe(int) `json:",omitempty"`,
}

Wire_State :: struct {
	doc: model.Node,
	selection: Wire_Selection,
	storedMarks: Maybe([]model.Mark) `json:",omitempty"`,
}

wire_state :: proc(state: State) -> Wire_State {
	out := Wire_State {
		doc = model.to_node(state.schema, state.doc),
	}
	switch sel in state.selection {
	case Text_Selection:
		out.selection = {"text", sel.anchor, sel.head}
	case Node_Selection:
		out.selection = {
			type = "node",
			anchor = sel.pos,
		}
	case All_Selection:
		out.selection = {
			type = "all",
		}
	}
	if stored, has := state.stored_marks.?; has {
		out.storedMarks = stored_marks_slice(state.schema, stored)
	}
	return out
}

read_state :: proc(schema: model.Schema, snapshot: Wire_State, check_content := true) -> (State, bool) {
	return state_from_fields(schema, snapshot, check_content, false)
}

@(private = "file")
temp_wire_state :: proc(state: State) -> Wire_State {
	context.allocator = context.temp_allocator
	return wire_state(state)
}

// Register for typeid_of(State) with core:encoding/json to serialize states
// nested in other objects. The host owns the JSON marshaler registry.
marshal_state :: proc(writer: io.Writer, value: any, options: ^json.Marshal_Options) -> json.Marshal_Error {
	return json.marshal_to_writer(writer, temp_wire_state(value.(State)), options^)
}

// Named plugin fields share the top-level object with the built-in fields.
// Names are JSON property -> plugin key, and are optional in both directions.
state_to_json :: proc(state: State, names: map[string]string = nil) -> (string, bool) {
	if "doc" in names || "selection" in names {
		return "", false
	}
	snapshot := temp_wire_state(state)
	fields := write_plugin_fields(state, names, context.temp_allocator)
	if "storedMarks" in fields {
		snapshot.storedMarks = nil
	}
	if len(fields) == 0 {
		base, err := json.marshal(snapshot)
		if err != nil {
			return "", false
		}
		return string(base), true
	}
	base, err := json.marshal(snapshot, allocator = context.temp_allocator)
	if err != nil || len(base) < 2 || base[len(base) - 1] != '}' {
		return "", false
	}
	extra, fields_err := json.marshal(fields, {sort_maps_by_key = true}, context.temp_allocator)
	if fields_err != nil || len(extra) < 2 || extra[0] != '{' {
		return "", false
	}
	// Both encodings are non-empty JSON objects. Keep wire_state's field
	// order and let the JSON encoder escape plugin names and values.
	return strings.concatenate({string(base[:len(base) - 1]), ",", string(extra[1:])}), true
}

state_from_json :: proc(
	schema: model.Schema,
	text: string,
	plugins: []Plugin = nil,
	names: map[string]string = nil,
) -> (State, bool) {
	snapshot: Wire_State
	if json.unmarshal_string(text, &snapshot, .JSON, allocator = context.temp_allocator) != nil {
		return {}, false
	}
	state, ok := read_state(schema, snapshot)
	if !ok {
		return {}, false
	}
	if len(names) == 0 {
		return configure(state, plugins)
	}
	value, err := json.parse_string(text, .JSON, parse_integers = true, allocator = context.temp_allocator)
	object, is_object := value.(json.Object)
	if err != .None || !is_object {
		return {}, false
	}
	fields := make(model.Attrs, allocator = context.temp_allocator)
	for name in names {
		field, present := object[name]
		if !present {
			continue
		}
		switch v in field {
		case json.Null:
			fields[name] = nil
		case json.Integer:
			fields[name] = int(v)
		case json.String:
			fields[name] = strings.clone(string(v))
		case json.Boolean:
			fields[name] = bool(v)
		case json.Float, json.Array, json.Object:
			return {}, false
		case:
			return {}, false
		}
	}
	return configure_fields(state, plugins, names, fields)
}

// Creation supplies a schema-valid default document and a selection at its
// start when omitted. Deserializing a saved state requires both fields.
initial_state :: proc(schema: model.Schema, options := Wire_State{}) -> (State, bool) {
	return state_from_fields(schema, options, true, true)
}

@(private = "file")
state_from_fields :: proc(
	schema: model.Schema,
	snapshot: Wire_State,
	check_content, supply_defaults: bool,
) -> (State, bool) {
	root := snapshot.doc
	if supply_defaults && root.type == "" {
		ok: bool
		root, ok = model.default_node(schema, model.schema_top_node(schema), nil)
		if !ok {
			return {}, false
		}
	}
	doc, ok := model.from_node(schema, root, check_content)
	if !ok {
		return {}, false
	}

	tr := transaction(State{schema = schema, doc = doc})
	anchor, has_anchor := snapshot.selection.anchor.(int)
	head, has_head := snapshot.selection.head.(int)
	valid := false
	switch snapshot.selection.type {
	case "":
		valid = supply_defaults && select_near(&tr, 0)
	case "text":
		valid = has_anchor && has_head && set_selection(&tr, {anchor, head})
	case "node":
		valid = has_anchor && select_node(&tr, anchor)
	case "all":
		valid = select_all(&tr)
	}
	if !valid {
		return {}, false
	}

	state := tr.current
	if marks, present := snapshot.storedMarks.([]model.Mark); present {
		stored := Stored_Marks{}
		if len(marks) > 0 {
			for mark in marks {
				rank := model.mark_rank(schema.mark_rules, mark)
				if rank < 0 {
					return {}, false
				}
				mrule := schema.mark_rules[rank]
				for key in mark.attrs {
					known_attr := false
					for spec in mrule.attributes {
						if spec.name == key {
							known_attr = true
							break
						}
					}
					if !known_attr {
						return {}, false
					}
				}
				if !model.is_ok(model.validate_attrs(mark.type, mark.attrs, mrule.attributes, context.temp_allocator)) {
					return {}, false
				}
			}
			styles := make([]model.Mark, len(marks))
			for mark, i in marks {
				styles[i] = model.clone_mark(mark)
			}
			stored = stored_marks_for(schema, styles)
		}
		state.stored_marks = stored
	}

	return state, true
}
