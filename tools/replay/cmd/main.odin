package main

import actions ".."
import "pm:history"
import "pm:model"
import "pm:schema_basic"
import "pm:state"
import "pm:transform"
import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:strings"

Wire_Attribute_Spec :: struct {
	name, types: string,
	required: bool,
}

Wire_Content_Type :: struct {
	name, group, content: string,
	inline, required_attrs, isolating, defining, no_marks: bool,
	defining_content, defining_context: bool,
	linebreak, atom, code, non_selectable: bool,
	default_attrs: model.Attrs,
	attributes: []Wire_Attribute_Spec,
}

Wire_Mark_Rule :: struct {
	name, group, excludes: string,
	noninclusive: bool,
	attributes: []Wire_Attribute_Spec,
}

parse_attr_kinds :: proc(spec: string) -> model.Attr_Kinds {
	kinds: model.Attr_Kinds
	rest := spec
	for part in strings.split_iterator(&rest, "|") {
		switch part {
		case "null":
			kinds += {.Null}
		case "number":
			kinds += {.Number}
		case "boolean":
			kinds += {.Boolean}
		case "string":
			kinds += {.String}
		}
	}
	return kinds
}

to_attribute_specs :: proc(wire: []Wire_Attribute_Spec) -> []model.Attribute_Spec {
	if len(wire) == 0 {
		return nil
	}
	out := make([]model.Attribute_Spec, len(wire))
	for spec, i in wire {
		out[i] = {
			name = spec.name,
			types = parse_attr_kinds(spec.types),
			required = spec.required,
		}
	}
	return out
}

to_content_types :: proc(wire: []Wire_Content_Type) -> []model.Content_Type {
	if len(wire) == 0 {
		return nil
	}
	out := make([]model.Content_Type, len(wire))
	for spec, i in wire {
		flags: model.Node_Flags
		if spec.inline {
			flags += {.Inline}
		}
		if spec.required_attrs {
			flags += {.Required_Attrs}
		}
		if spec.isolating {
			flags += {.Isolating}
		}
		if spec.defining {
			flags += {.Defining}
		}
		if spec.no_marks {
			flags += {.No_Marks}
		}
		if spec.defining_content {
			flags += {.Defining_Content}
		}
		if spec.defining_context {
			flags += {.Defining_Context}
		}
		if spec.linebreak {
			flags += {.Linebreak}
		}
		if spec.atom {
			flags += {.Atom}
		}
		if spec.code {
			flags += {.Code}
		}
		if spec.non_selectable {
			flags += {.Non_Selectable}
		}
		out[i] = {
			name = spec.name,
			group = spec.group,
			content = spec.content,
			flags = flags,
			default_attrs = spec.default_attrs,
			attributes = to_attribute_specs(spec.attributes),
		}
	}
	return out
}

to_mark_rules :: proc(wire: []Wire_Mark_Rule) -> []model.Mark_Rule {
	if len(wire) == 0 {
		return nil
	}
	out := make([]model.Mark_Rule, len(wire))
	for rule, i in wire {
		out[i] = {
			name = rule.name,
			group = rule.group,
			excludes = rule.excludes,
			noninclusive = rule.noninclusive,
			attributes = to_attribute_specs(rule.attributes),
		}
	}
	return out
}

Request :: struct {
	initial: state.Wire_State,
	actions: []actions.Action,
	types: []Wire_Content_Type,
	mark_rules: []Wire_Mark_Rule `json:"markRules"`,
	unchecked: bool,
}

Observation :: struct {
	handled: bool,
	state: state.Wire_State,
	steps: []transform.Wire_Step,
}

main :: proc() {
	slice_mode := len(os.args) == 3 && os.args[1] == "--slice"
	if !slice_mode && len(os.args) != 2 {
		fmt.eprintln("usage: replay [--slice] request.json")
		os.exit(2)
	}
	arena: virtual.Arena
	defer virtual.arena_destroy(&arena)
	context.allocator = virtual.arena_allocator(&arena)
	bytes, err := os.read_entire_file(os.args[len(os.args) - 1], context.allocator)
	if err != nil {
		fmt.eprintln(err)
		os.exit(1)
	}
	if slice_mode {
		print_slice(bytes)
	} else {
		run_actions(bytes)
	}
}

print_slice :: proc(bytes: []u8) {
	request: struct {
		doc: model.Node,
		from, to: int,
		include_parents: bool `json:"includeParents"`,
	}
	if parse_err := json.unmarshal(bytes, &request); parse_err != nil {
		fmt.eprintln(parse_err)
		os.exit(1)
	}
	schema := schema_basic.schema()
	doc, ok := model.from_node(schema, request.doc, false)
	if !ok ||
	   request.from < 0 ||
	   request.to < request.from ||
	   request.to > model.document_size(doc) ||
	   !model.scalar_boundary(doc, request.from) ||
	   !model.scalar_boundary(doc, request.to) {
		fmt.eprintln("invalid slice input")
		os.exit(1)
	}
	slice, sliced := model.slice_between(schema, doc, request.from, request.to, request.include_parents)
	if !sliced {
		fmt.eprintln("invalid slice input")
		os.exit(1)
	}
	output, encode_err := json.marshal(slice)
	if encode_err != nil {
		fmt.eprintln(encode_err)
		os.exit(1)
	}
	fmt.println(string(output))
}

run_actions :: proc(bytes: []u8) {
	request: Request
	if parse_err := json.unmarshal(bytes, &request); parse_err != nil {
		fmt.eprintln(parse_err)
		os.exit(1)
	}
	schema := schema_basic.schema()
	if len(request.types) > 0 {
		mark_rules := to_mark_rules(request.mark_rules)
		names := make([]string, len(mark_rules))
		for rule, i in mark_rules {
			names[i] = rule.name
		}
		ok: bool
		schema, ok = model.compile_schema(to_content_types(request.types), names, mark_rules)
		if !ok {
			fmt.eprintln("invalid schema")
			os.exit(1)
		}
	}
	cur, valid := state.read_state(schema, request.initial, !request.unchecked)
	if !valid {
		fmt.eprintln("invalid initial state")
		os.exit(1)
	}
	hist: history.History
	results := make([]Observation, len(request.actions))
	for action, i in request.actions {
		tr, handled := actions.run(cur, &hist, action)
		steps := make([]transform.Wire_Step, len(tr.steps))
		for step, j in tr.steps {
			steps[j] = transform.wire_step(step)
		}
		if handled {
			cur, valid = state.apply_transaction(cur, tr)
			assert(valid)
			history.record(&hist, tr, i, !action.group)
		}
		results[i] = {handled, state.wire_state(cur), steps}
	}
	output, encode_err := json.marshal(results)
	if encode_err != nil {
		fmt.eprintln(encode_err)
		os.exit(1)
	}
	fmt.println(string(output))
}
