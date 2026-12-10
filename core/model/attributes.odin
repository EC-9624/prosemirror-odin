package model

import "core:strings"

Attr_Value :: union {
	int,
	string,
	bool,
}

Attrs :: map[string]Attr_Value

Attr_Kind :: enum {
	Null,
	Number,
	Boolean,
	String,
}

Attr_Kinds :: bit_set[Attr_Kind]

Attribute_Spec :: struct {
	name: string,
	types: Attr_Kinds,
	required: bool,
}

clone_attr :: proc(value: Attr_Value, allocator := context.allocator) -> Attr_Value {
	if s, ok := value.(string); ok {
		return strings.clone(s, allocator)
	}
	return value
}

clone_attrs :: proc(attrs: Attrs, allocator := context.allocator) -> Attrs {
	if len(attrs) == 0 {
		return nil
	}
	out := make(Attrs, allocator = allocator)
	for key, value in attrs {
		out[strings.clone(key, allocator)] = clone_attr(value, allocator)
	}
	return out
}

same_attrs :: proc(a, b: Attrs) -> bool {
	if len(a) != len(b) {
		return false
	}
	for key, value in a {
		if other, ok := b[key]; !ok || other != value {
			return false
		}
	}
	return true
}

effective_attrs :: proc(rule: Rule, attrs: Attrs) -> Attrs {
	if len(rule.default_attrs) == 0 {
		return nil
	}
	out := make(Attrs)
	for name, fallback in rule.default_attrs {
		value, passed := attrs[name]
		out[strings.clone(name)] = clone_attr(value if passed else fallback)
	}
	return out
}

@(private = "file")
attr_kind_name :: proc(kind: Attr_Kind) -> string {
	switch kind {
	case .Null:
		return "null"
	case .Number:
		return "number"
	case .Boolean:
		return "boolean"
	case .String:
		return "string"
	}
	return "null"
}

validate_attrs :: proc(
	name: string,
	attrs: Attrs,
	specs: []Attribute_Spec,
	allocator := context.allocator,
) -> Model_Error {
	for spec in specs {
		value, has := attrs[spec.name]
		if !has {
			if spec.required {
				return {
					kind = .Missing_Required_Attr,
					message = strings.concatenate(
						{"No value supplied for attribute ", spec.name},
						allocator,
					),
				}
			}
			continue
		}
		if spec.types == {} {
			continue
		}
		kind := Attr_Kind.Null
		switch _ in value {
		case int:
			kind = .Number
		case bool:
			kind = .Boolean
		case string:
			kind = .String
		}
		if kind not_in spec.types {
			b := strings.builder_make(allocator)
			strings.write_string(&b, "Expected value of type ")
			first := true
			for expected in Attr_Kind {
				if expected not_in spec.types {
					continue
				}
				if !first {
					strings.write_byte(&b, ',')
				}
				first = false
				strings.write_string(&b, attr_kind_name(expected))
			}
			strings.write_string(&b, " for attribute ")
			strings.write_string(&b, spec.name)
			strings.write_string(&b, " on type ")
			strings.write_string(&b, name)
			strings.write_string(&b, ", got ")
			strings.write_string(&b, attr_kind_name(kind))
			return {kind = .Invalid_Attr_Type, message = strings.to_string(b)}
		}
	}
	return {}
}
