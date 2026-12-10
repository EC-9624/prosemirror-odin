package transform

import "../model"
import "core:encoding/json"
import "core:math"

// Use optional values on the wire: upstream distinguishes an absent field
// from a required zero (e.g. insert: 0 on an unwrapping ReplaceAroundStep).
Wire_Slice :: struct {
	content: []model.Node,
	open_start: Maybe(int) `json:"openStart,omitempty"`,
	open_end: Maybe(int) `json:"openEnd,omitempty"`,
}

Wire_Step :: struct {
	step_type: string `json:"stepType"`,
	from, to: Maybe(int) `json:",omitempty"`,
	slice: Maybe(Wire_Slice) `json:",omitempty"`,
	structure: Maybe(bool) `json:",omitempty"`,
	mark: Maybe(model.Mark) `json:",omitempty"`,
	gap_from: Maybe(int) `json:"gapFrom,omitempty"`,
	gap_to: Maybe(int) `json:"gapTo,omitempty"`,
	insert: Maybe(int) `json:",omitempty"`,
	steps: Maybe([]Wire_Step) `json:",omitempty"`,
	pos: Maybe(int) `json:",omitempty"`,
	attr: string `json:",omitempty"`,
	value: json.Value `json:",omitempty"`,
}

@(private = "file")
wire_slice :: proc(s: model.Slice) -> Maybe(Wire_Slice) {
	if len(s.content) == 0 {
		return nil
	}
	out := Wire_Slice {
		content = s.content,
	}
	if s.open_start > 0 {
		out.open_start = s.open_start
	}
	if s.open_end > 0 {
		out.open_end = s.open_end
	}
	return out
}

@(private = "file")
slice_from_wire :: proc(w: Maybe(Wire_Slice)) -> model.Slice {
	ws, has := w.?
	if !has {
		return {}
	}
	return {
		content = ws.content,
		open_start = ws.open_start.? or_else 0,
		open_end = ws.open_end.? or_else 0,
	}
}

attr_to_wire :: proc(v: model.Attr_Value) -> json.Value {
	switch val in v {
	case int:
		return json.Integer(val)
	case string:
		return json.String(val)
	case bool:
		return json.Boolean(val)
	}
	return json.Null(nil)
}

attr_from_wire :: proc(v: json.Value) -> (val: model.Attr_Value, ok: bool) {
	switch x in v {
	case json.Null:
		return nil, true
	case json.Integer:
		return int(x), true
	case json.Float:
		if math.trunc(f64(x)) == f64(x) {
			return int(x), true
		}
		return nil, false
	case json.Boolean:
		return bool(x), true
	case json.String:
		return string(x), true
	case json.Array, json.Object:
		return nil, false
	}
	return nil, true
}

wire_step :: proc(step: Step) -> Wire_Step {
	switch s in step {
	case Replace_Step:
		out := Wire_Step {
			step_type = "replace",
			from = s.from,
			to = s.to,
			slice = wire_slice(s.slice),
		}
		if s.structure {
			out.structure = true
		}
		return out
	case Replace_Around_Step:
		out := Wire_Step {
			step_type = "replaceAround",
			from = s.from,
			to = s.to,
			slice = wire_slice(s.slice),
			gap_from = s.gap_from,
			gap_to = s.gap_to,
			insert = s.insert,
		}
		if s.structure {
			out.structure = true
		}
		return out
	case Add_Mark_Step:
		return {step_type = "addMark", from = s.from, to = s.to, mark = s.mark}
	case Remove_Mark_Step:
		return {step_type = "removeMark", from = s.from, to = s.to, mark = s.mark}
	case Mark_Set_Step:
		parts := make([]Wire_Step, len(s.steps))
		for part, i in s.steps {
			parts[i] = wire_step(part)
		}
		return {step_type = "markSet", steps = parts}
	case Attr_Step:
		return {step_type = "attr", pos = s.pos, attr = s.attr, value = attr_to_wire(s.value)}
	case Doc_Attr_Step:
		return {step_type = "docAttr", attr = s.attr, value = attr_to_wire(s.value)}
	case Add_Node_Mark_Step:
		return {step_type = "addNodeMark", pos = s.pos, mark = s.mark}
	case Remove_Node_Mark_Step:
		return {step_type = "removeNodeMark", pos = s.pos, mark = s.mark}
	}
	return {}
}

step_from_wire :: proc(w: Wire_Step) -> (step: Step, ok: bool) {
	switch w.step_type {
	case "replace":
		from := w.from.? or_return
		to := w.to.? or_return
		return Replace_Step {
			from = from,
			to = to,
			slice = slice_from_wire(w.slice),
			structure = w.structure.? or_else false,
		}, true
	case "replaceAround":
		from := w.from.? or_return
		to := w.to.? or_return
		gap_from := w.gap_from.? or_return
		gap_to := w.gap_to.? or_return
		insert := w.insert.? or_return
		return Replace_Around_Step {
			from = from,
			to = to,
			gap_from = gap_from,
			gap_to = gap_to,
			insert = insert,
			slice = slice_from_wire(w.slice),
			structure = w.structure.? or_else false,
		}, true
	case "addMark":
		from := w.from.? or_return
		to := w.to.? or_return
		mark := w.mark.? or_return
		return Add_Mark_Step{from = from, to = to, mark = mark}, true
	case "removeMark":
		from := w.from.? or_return
		to := w.to.? or_return
		mark := w.mark.? or_return
		return Remove_Mark_Step{from = from, to = to, mark = mark}, true
	case "markSet":
		wire_parts := w.steps.? or_else nil
		parts := make([]Step, len(wire_parts))
		for part, i in wire_parts {
			parts[i] = step_from_wire(part) or_return
		}
		return Mark_Set_Step{steps = parts}, true
	case "attr":
		pos := w.pos.? or_return
		val := attr_from_wire(w.value) or_return
		return Attr_Step{pos = pos, attr = w.attr, value = val}, true
	case "docAttr":
		val := attr_from_wire(w.value) or_return
		return Doc_Attr_Step{attr = w.attr, value = val}, true
	case "addNodeMark":
		pos := w.pos.? or_return
		mark := w.mark.? or_return
		return Add_Node_Mark_Step{pos = pos, mark = mark}, true
	case "removeNodeMark":
		pos := w.pos.? or_return
		mark := w.mark.? or_return
		return Remove_Node_Mark_Step{pos = pos, mark = mark}, true
	case "":
		return nil, true
	}
	return nil, false
}
