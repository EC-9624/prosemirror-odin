package model

Model_Error_Kind :: enum {
	None,
	Unknown_Node_Type,
	Unknown_Mark_Type,
	Cannot_Create_Text,
	Missing_Required_Attr,
	Invalid_Attr_Type,
	Invalid_Content,
	Invalid_Mark,
	Position_Out_Of_Range,
	Invalid_Slice,
	Open_Depth_Too_Deep,
	Inconsistent_Open_Depth,
	Cannot_Join,
}

Model_Error :: struct {
	kind: Model_Error_Kind,
	message: string,
}

error_message :: proc(err: Model_Error) -> string {
	return err.message
}

is_ok :: proc(err: Model_Error) -> bool {
	return err.kind == .None
}
