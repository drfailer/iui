package iui

// Design choice:
// - we don't store component data:
//   @(static) window_data: ui.Window
//   ui.window(&window_data) {}

import "base:runtime"
import "core:hash"
import "core:mem"
import "core:text/edit"
import "core:strings"
import "core:fmt"
import "core:c"
import rl "vendor:raylib"

// TODO: z indexing support
// TODO: pane border
// TODO: scrollbox
// TODO: header title external padding (outside of the rectangle)
// TODO: style should be an argument

// constants ///////////////////////////////////////////////////////////////////

LAYOUT_STACK_SIZE    :: #config(UI_LAYOUT_STACK_SIZE,    16)
CONTAINER_STACK_SIZE :: #config(UI_CONTAINER_STACK_SIZE, 16)
ID_STACK_SIZE        :: #config(UI_ID_STACK_SIZE, 32)

EDIT_UNDO_STATE_SCRATCH_CAPACITY :: #config(UI_EDIT_UNDO_STATE_SCRATCH_CAPACITY, 1024)
EDIT_UNDO_TEXT_SCRATCH_CAPACITY  :: #config(UI_EDIT_UNDO_TEXT_SCRATCH_CAPACITY,  1024)

FIT_CONTENT_WIDTH  :: 0
FIT_CONTENT_HEIGHT :: 0
FIT_CONTENT_SIZE   :: 0

// types ///////////////////////////////////////////////////////////////////////

Id :: #type u32

Rect :: struct { x, y, w, h: f32 }

Padding :: struct { l, r, t, b: f32 }
Border_Data :: struct($T: typeid) { l, r, t, b: T }

Container_Opt :: enum {
    Resizable_W,
    Resizable_H,
    Moveable,
    // TODO: scrollable?
}
Container_Opts :: bit_set[Container_Opt]

Container :: struct {
    x, y, w, h           : f32,
    zindex               : u8,
    content_w, content_h : f32,
    scroll_offset        : [2]f32,
    opts                 : Container_Opts,
}

Layout_Mode :: enum { Column, Row }
Layout :: struct {
    mode          : Layout_Mode,
    xoffset       : f32,
    yoffset       : f32,
    w, h          : f32,
    padding       : Padding,
    item_spacing  : f32,
    item_sizes    : []f32,
    size          : f32,
    item_index    : int,
}

Measure_Text_Proc :: #type proc(text: string, font: rl.Font)

// draw stack //////////////////////////////////////////////////////////////////

Command_Rect :: struct { x, y, w, h, corner_radius: f32, color: rl.Color }
Command_Text :: struct { text: string, x, y: f32, font: rl.Font, font_size: f32, color: rl.Color }
Command_Clip :: struct { x, y, w, h: f32, begin: bool }
Draw_Command :: union { Command_Rect, Command_Text, Command_Clip }

Draw_Stack :: struct {
    zqueues   : [256][dynamic]Draw_Command,
    max_index : u8,
    allocator : mem.Allocator,
}

draw_stack_init :: proc(queue: ^Draw_Stack, allocator := context.allocator) {
    queue.allocator = allocator
    queue.zqueues[0] = make([dynamic]Draw_Command, allocator = allocator)
}

draw_stack_destroy :: proc(queue: ^Draw_Stack) {
    for &queue in queue.zqueues {
        delete(queue)
    }
}

draw_stack_push :: proc(queue: ^Draw_Stack, zindex: u8, command: Draw_Command) {
    append(&queue.zqueues[zindex], command)
    queue.max_index = max(queue.max_index, zindex)
}

// globals /////////////////////////////////////////////////////////////////////

global_hot_id           : Id
global_active_id        : Id
global_focus_flag       : bool
global_hot_container_id : Id

global_draw_stack        : Draw_Stack
global_measure_text_proc : Measure_Text_Proc

global_mouse_position  : [2]f32
global_mouse_motion    : [2]f32
global_mouse_left_down : bool

global_layout_stack    : [dynamic; LAYOUT_STACK_SIZE]Layout
global_container_stack : [dynamic; CONTAINER_STACK_SIZE]^Container
global_clip_stack      : [dynamic; CONTAINER_STACK_SIZE]Rect
global_id_stack        : [dynamic; ID_STACK_SIZE]int

global_container_map   : map[Id]^Container // TODO: find a way to avoid double hashing
global_container_arena : mem.Dynamic_Arena

global_edit_undo_state_scratch : mem.Scratch
global_edit_undo_text_scratch  : mem.Scratch
global_edit_state              : edit.State

// styles //////////////////////////////////////////////////////////////////////

// UI //////////////////////////////////

UI_Style :: struct {
    font       : rl.Font,
    font_size  : f32,
    text_color : rl.Color,
}

style_ui := UI_Style{
    text_color = {185, 148, 104, 255},
}

// Button //////////////////////////////

Button_Style :: struct {
    padding          : Padding,
    text_color       : rl.Color,
    color            : rl.Color,
    hover_color      : rl.Color,
    pressed_color    : rl.Color,
    border_color     : rl.Color,
    border_thickness : f32,
    corner_radius    : f32,
}

style_button := Button_Style{
    padding          = {4, 4, 4, 4},
    text_color       = {185, 148, 104, 255},
    color            = {0, 0, 0, 255},
    hover_color      = {46, 46, 46, 255},
    pressed_color    = {0, 0, 0, 255},
    border_color     = {19, 19, 19, 255},
    border_thickness = 1,
    corner_radius    = 0,
}

// Checkbox ////////////////////////////

Checkbox_Style :: struct {
    box_color   : rl.Color,
    label_color : rl.Color,
}

style_checkbox := Checkbox_Style{
    box_color   = {185, 148, 104, 255},
    label_color = {185, 148, 104, 255},
}

CHECKBOX_BORDER_SIZE   :: 1
CHECKBOX_LABEL_SPACING :: 4

// Slider //////////////////////////////

Slider_Style :: struct {
    thumb_height     : f32,
    thumb_width      : f32,
    thumb_radius     : f32,
    bar_height       : f32,
    border_thickness : f32,
    thumb_color      : rl.Color,
    bar_color        : rl.Color,
    border_color     : rl.Color,
}

style_slider := Slider_Style{
    thumb_height     = 16,
    thumb_width      = 4,
    thumb_radius     = 0,
    bar_height       = 16,
    border_thickness = 1,
    thumb_color      = {185, 148, 104, 255},
    bar_color        = {0, 0, 0, 255},
    border_color     = {19, 19, 19, 255},
}

DEFAULT_SLIDER_WIDTH :: 60

// Header //////////////////////////////

Header_Level_Style :: struct {
    padding          : Padding,
    text_color       : rl.Color,
    color            : rl.Color,
    hover_color      : rl.Color,
    pressed_color    : rl.Color,
    border_color     : rl.Color,
    border_thickness : f32,
    openned_symbol   : string,
    closed_symbol    : string,
}

Header_Style :: [3]Header_Level_Style

style_header := Header_Style{
    {
        padding          = {4, 4, 4, 4},
        text_color       = {185, 148, 104, 255},
        color            = {64, 64, 64, 255},
        hover_color      = {46, 46, 46, 255},
        pressed_color    = {0, 0, 0, 255},
        border_color     = {19, 19, 19, 255},
        border_thickness = 1,
        openned_symbol   = "v",
        closed_symbol    = ">",
    },
    {
        padding          = {4, 4, 4, 4},
        text_color       = {185, 148, 104, 255},
        color            = {64, 64, 64, 255},
        hover_color      = {46, 46, 46, 255},
        pressed_color    = {0, 0, 0, 255},
        border_color     = {19, 19, 19, 255},
        border_thickness = 1,
        openned_symbol   = "-",
        closed_symbol    = "+",
    },
    {
        padding          = {4, 4, 4, 4},
        text_color       = {185, 148, 104, 255},
        color            = {64, 64, 64, 255},
        hover_color      = {46, 46, 46, 255},
        pressed_color    = {0, 0, 0, 255},
        border_color     = {19, 19, 19, 255},
        border_thickness = 1,
        openned_symbol   = "-",
        closed_symbol    = "+",
    },
}
HEADER_SYMBOL_SPACING :: 20

// Command_Text Input //////////////////////////

Text_Input_Style :: struct {
    idle_background_color    : rl.Color,
    focused_background_color : rl.Color,
    caret_color              : rl.Color,
    border_color             : rl.Color,
    selection_color          : rl.Color,
    text_color               : rl.Color,
    selected_text_color      : rl.Color,
    padding                  : Padding,
}

style_text_input := Text_Input_Style{
    idle_background_color    = rl.Color{0, 0, 0, 255},
    focused_background_color = rl.Color{10, 10, 10, 255},
    caret_color              = rl.Color{255, 207, 170, 255},
    border_color             = rl.Color{19, 19, 19, 255},
    selection_color          = rl.Color{46, 46, 46, 255},
    text_color               = rl.Color{185, 148, 104, 255},
    selected_text_color      = rl.Color{185, 148, 104, 255},
    padding                  = Padding{2, 2, 2, 2},
}

TEXT_INPUT_CARET_SIZE :: 2
TEXT_INPUT_BORDER_THICKNESS :: 1

// Scrollbar ///////////////////////////////////

Scrollbar_Style :: struct {
    size                : f32,
    thumb_idle_color    : rl.Color,
    thumb_hovered_color : rl.Color,
    thumb_clicked_color : rl.Color,
    track_color         : rl.Color,
}

style_scrollbar := Scrollbar_Style{
    size                = 10,
    thumb_idle_color    = rl.Color{40, 40, 40, 255},
    thumb_hovered_color = rl.Color{60, 60, 60, 255},
    thumb_clicked_color = rl.Color{30, 30, 30, 255},
    track_color         = rl.Color{0, 0, 0, 255},
}
SCROLLBAR_MIN_THUMB_SIZE :: 5

// init / fini /////////////////////////////////////////////////////////////////

init :: proc() {
    global_hot_id = 0
    global_active_id = 0
    mem.scratch_init(&global_edit_undo_state_scratch, EDIT_UNDO_STATE_SCRATCH_CAPACITY)
    mem.scratch_init(&global_edit_undo_text_scratch, EDIT_UNDO_TEXT_SCRATCH_CAPACITY)
    edit.init(&global_edit_state,
              mem.scratch_allocator(&global_edit_undo_state_scratch),
              mem.scratch_allocator(&global_edit_undo_text_scratch))
    draw_stack_init(&global_draw_stack)
    mem.dynamic_arena_init(&global_container_arena)
    global_container_map = make(map[Id]^Container)
}

fini :: proc() {
    draw_stack_destroy(&global_draw_stack)
    edit.destroy(&global_edit_state)
    mem.scratch_destroy(&global_edit_undo_state_scratch)
    mem.scratch_destroy(&global_edit_undo_text_scratch)
    mem.dynamic_arena_destroy(&global_container_arena)
    delete(global_container_map)
}

init_frame :: proc(screen_w, screen_h: f32) {
    container := get_container(0)
    global_hot_id = 0

    global_hot_container_id = 0
    hot_container_z_index : u8 = 0
    hot_container: ^Container = container
    for id, container in global_container_map {
        if is_region_hovered(container.x, container.y, container.w, container.h) && container.zindex >= hot_container_z_index {
            // sub-containers have the priority
            if container.w <= hot_container.w && container.h <= hot_container.h {
                global_hot_container_id = id
                hot_container = container
            }
        }
    }

    container.x = 0
    container.y = 0
    container.w = screen_w
    container.h = screen_h

    // reset container & layout stack
    clear(&global_container_stack)
    append(&global_container_stack, container)
    clear(&global_layout_stack)
    append(&global_layout_stack, {})

    // reset the clip satck
    clear(&global_clip_stack)
    append(&global_clip_stack, {0, 0, screen_w, screen_h})

    // get events (things can change within a frame so we collect at the start)
    global_mouse_motion = rl.GetMousePosition() - global_mouse_position
    global_mouse_position = rl.GetMousePosition()
    global_mouse_left_down = rl.IsMouseButtonDown(.LEFT)

    rl.BeginDrawing()
}

fini_frame :: proc() {
    container_pop_floating()

    if !global_mouse_left_down && !global_focus_flag {
        global_active_id = 0
    }

    for &zstack in global_draw_stack.zqueues[:global_draw_stack.max_index + 1] {
        #reverse for cmd_variant in zstack {
            switch cmd in cmd_variant {
            case Command_Rect:
                // TODO: add the border to the options
                if cmd.corner_radius == 0 {
                    rl.DrawRectangleRec({cmd.x, cmd.y, cmd.w, cmd.h}, cmd.color)
                } else {
                    rl.DrawRectangleRounded({cmd.x, cmd.y, cmd.w, cmd.h}, cmd.corner_radius, 4, cmd.color)
                }
            case Command_Text:
                rl_draw_text_ex(cmd.font, cmd.text, {cmd.x, cmd.y}, cmd.font_size, 0, cmd.color)
            case Command_Clip:
                if cmd.begin {
                    current_clip := global_clip_stack[len(global_clip_stack) - 1]
                    x, y, w, h := current_clip.x, current_clip.y, current_clip.w, current_clip.h
                    xl := clamp(cmd.x, x, x + w)
                    yl := clamp(cmd.y, y, y + h)
                    xh := clamp(cmd.x + cmd.w, x, x + w)
                    yh := clamp(cmd.y + cmd.h, y, y + h)
                    x = xl
                    y = yl
                    w = xh - xl
                    h = yh - yl
                    append(&global_clip_stack, {x, y, w, h})
                    rl.BeginScissorMode(cast(i32)x, cast(i32)y, cast(i32)w, cast(i32)h)
                } else {
                    rl.EndScissorMode()
                    pop(&global_clip_stack)
                    clip := global_clip_stack[len(global_clip_stack) - 1]
                    rl.BeginScissorMode(cast(i32)clip.x, cast(i32)clip.y, cast(i32)clip.w, cast(i32)clip.h)
                }
            }
        }
        clear(&zstack)
    }
    rl.EndScissorMode()
    rl.EndDrawing()
    free_all(context.temp_allocator)
}

// id & draw ///////////////////////////////////////////////////////////////////

push_id :: proc(id: int) {
    append(&global_id_stack, id)
}

pop_id :: proc(id: int) {
    pop(&global_id_stack)
}

id_stack_top :: proc() -> int {
    if len(global_id_stack) == 0 do return 0
    return global_id_stack[len(global_id_stack) - 1]
}

//
// The id is generated using: [id stack top|8][source line|8][source file path address|8]
//
get_id :: proc(loc: runtime.Source_Code_Location) -> Id {
    pushed_id := id_stack_top()
    line      := loc.line
    path_addr := raw_data(loc.file_path)
    data, err := mem.alloc_bytes_non_zeroed(2*size_of(int) + size_of(rawptr), 8, context.temp_allocator)
    offset    := 0

    assert(err == nil, "id generator buffer allocation failed")

    mem.copy(raw_data(data[offset:]), &pushed_id,   size_of(int))
    offset += size_of(int)
    mem.copy(raw_data(data[offset:]), &line,    size_of(int))
    offset += size_of(int)
    mem.copy(raw_data(data[offset:]), &path_addr, size_of(rawptr))
    return hash.fnv32a(data)
}

draw_rect :: proc(x, y, w, h: f32, color: rl.Color, corner_radius: f32 = 0) {
    container := get_container()
    draw_stack_push(&global_draw_stack, container.zindex, Command_Rect{x, y, w, h, corner_radius, color})
}

draw_text :: proc(text: string, x, y: f32, color: rl.Color, font: Maybe(rl.Font) = nil, font_size: Maybe(f32) = nil) {
    container := get_container()
    font      := font.?      or_else style_ui.font
    font_size := font_size.? or_else style_ui.font_size
    draw_stack_push(&global_draw_stack, container.zindex, Command_Text{text, x, y, font, font_size, color})
}

measure_text :: proc(text: string, font: Maybe(rl.Font) = nil, font_size: Maybe(f32) = nil) -> [2]f32 {
    font      := font.?      or_else style_ui.font
    font_size := font_size.? or_else style_ui.font_size
    return rl_measure_text(font, text, font_size, 0)
}

begin_clip :: proc(x, y, w, h: f32) {
    container := get_container()
    draw_stack_push(&global_draw_stack, container.zindex, Command_Clip{x, y, w, h, true})
}

end_clip :: proc() {
    container := get_container()
    draw_stack_push(&global_draw_stack, container.zindex, Command_Clip{})
}

draw_base :: proc(x, y, w, h: f32, border_thickness, corner_radius: f32, color, border_color: rl.Color) {
    bt := border_thickness
    draw_rect(x + border_thickness, y + bt, w - 2*bt, h - 2*bt, color, corner_radius)
    draw_rect(x, y, w, h, border_color, corner_radius)
    return
}

// layout ///////////////////////////////////////////////////////////////////////

get_layout :: proc() -> ^Layout {
    return &global_layout_stack[len(global_layout_stack) - 1]
}

get_parent_layout :: proc() -> ^Layout {
    stack_size := len(global_layout_stack)
    if stack_size < 2 do return nil
    return &global_layout_stack[stack_size - 2]
}

//
// Floating layout function allow to push and pop standalone layouts that are
// not integrated in the current layout (ex: start a new layout for a floating
// window).
//

layout_push_floating :: proc(
    mode: Layout_Mode,
    x, y: f32,
    padding      := Padding{},
    item_spacing := f32(0),
    item_sizes   := []f32{},
    size         := f32(0),
) {
    append(&global_layout_stack, {
        mode         = mode,
        xoffset      = x + padding.l,
        yoffset      = y + padding.t,
        padding      = padding,
        item_spacing = item_spacing,
        item_sizes   = item_sizes,
        size         = size,
    })
}

layout_pop_floating :: proc() -> Layout {
    layout := get_layout()^
    if layout.mode == .Column {
        layout.h -= layout.item_spacing
    } else {
        layout.w -= layout.item_spacing
    }
    layout.w += layout.padding.l + layout.padding.r
    layout.h += layout.padding.t + layout.padding.b
    pop(&global_layout_stack)
    return layout
}

//
// These functions push and pop layouts in the current window (update the
// offsets of the new layout before push and after pop).
//

layout_push :: proc(
    mode: Layout_Mode,
    padding      := Padding{},
    item_spacing := f32(0),
    item_sizes   := []f32{},
    size         := f32(0),
) {
    current := get_layout()
    layout_push_floating(mode, current.xoffset, current.yoffset, padding, item_spacing, item_sizes, size)
}

layout_pop :: proc() -> Layout {
    layout := layout_pop_floating()
    layout_update(layout.w, layout.h)
    return layout
}

//
// Helper functions that update the current layout offsets before and after
// drawing a new item.
//

layout_update :: proc(w, h: f32) {
    layout := get_layout()
    if layout.mode == .Column {
        layout.yoffset += h + layout.item_spacing
        layout.h += h + layout.item_spacing
        layout.w = max(layout.w, w)
    } else {
        layout.xoffset += w + layout.item_spacing
        layout.w += w + layout.item_spacing
        layout.h = max(layout.h, h)
    }
    layout.item_index += 1
}

//
// layout items sizes
//

get_layout_item_size :: proc() -> (size: Maybe(f32)) {
    layout := get_layout()
    if layout.item_index < len(layout.item_sizes) {
        size = layout.item_sizes[layout.item_index]
    } else if len(layout.item_sizes) > 0 {
        size = layout.item_sizes[len(layout.item_sizes) - 1]
    }
    if value, ok := size.?; ok && value == FIT_CONTENT_SIZE {
        return nil
    }
    return size
}

compute_layout_item_width :: proc(w: f32) -> f32 {
    layout := get_layout()
    if layout.mode == .Column {
        return w if layout.size == FIT_CONTENT_WIDTH else layout.size - (layout.padding.l + layout.padding.r)
    }
    return get_layout_item_size().? or_else w
}

compute_layout_item_height :: proc(h: f32) -> f32 {
    layout := get_layout()
    if layout.mode == .Row {
        return h if layout.size == FIT_CONTENT_HEIGHT else layout.size - (layout.padding.t + layout.padding.b)
    }
    return get_layout_item_size().? or_else h
}

//
// Row and Column layout can accept size configurations that works the
// following way:
// - size: the size of the items in the oposit direction (width for column and
//         height for rows)
// - item size: the size of the items in the layout.
//
// The item size can have the folowing value:
// - empty slice (default value): no size is specified.
// - 0: don't specify a size for this item.
// - If there more items than sizes specified in the slice, the last size value
//   is used for the remaining items.
//

//
// Push column and row layouts (made to be used within an if statement).
//

@(deferred_none=layout_pop)
column :: proc(w: f32 = FIT_CONTENT_WIDTH, item_heights := []f32{}, padding: Padding = {}, item_spacing: f32 = 0) -> bool {
    size := w

    // when the size is unspecified, we try to deduce it from the parent
    if size <= 0 {
        parent_layout := get_layout()
        if parent_layout.mode == .Column {
            size = parent_layout.size
        } else {
            size = get_layout_item_size().? or_else FIT_CONTENT_WIDTH
        }
    }
    layout_push(.Column, item_sizes = item_heights, size = size, padding = padding, item_spacing = item_spacing)
    return true
}

@(deferred_none=layout_pop)
row :: proc(h: f32 = FIT_CONTENT_HEIGHT, item_widths := []f32{}, padding: Padding = {}, item_spacing: f32 = 0) -> bool {
    size := h

    // when the size is unspecified, we try to deduce it from the parent
    if size <= 0 {
        parent_layout := get_layout()
        if parent_layout.mode == .Row {
            size = parent_layout.size
        } else {
            size = get_layout_item_size().? or_else FIT_CONTENT_HEIGHT
        }
    }

    layout_push(.Row, item_sizes = item_widths, size = size, padding = padding, item_spacing = item_spacing)
    return true
}

//
// When the layout needs to be more complicated than columns and rows, users
// will have to create a box to allocated some space on the screen.
//

box_end :: proc(w, h: f32) {
    layout := get_layout()
    begin_clip(layout.xoffset, layout.yoffset, w, h)
    layout_update(w, h)
}

@(deferred_in=box_end)
box :: proc(w, h: f32) -> bool {
    end_clip()
    return true
}

// TODO: box with draw callback

// container ///////////////////////////////////////////////////////////////////

get_current_container :: proc() -> ^Container {
    return global_container_stack[len(global_container_stack) - 1]
}

get_container_from_id :: proc(id: Id) -> ^Container {
    if container, ok := global_container_map[id]; ok {
        return container
    }
    container := new(Container, mem.dynamic_arena_allocator(&global_container_arena))
    global_container_map[id] = container
    return container
}

get_container :: proc{get_current_container, get_container_from_id}

get_window_size :: proc() -> (w, h: f32) {
    main_container := global_container_stack[0]
    return main_container.w, main_container.h
}

container_push_floating :: proc(
    id: Id,
    x, y, w, h: f32,
    zindex := u8(0),
    padding := Padding{},
    opts := Container_Opts{},
) -> ^Container {
    container := get_container(id)

    if .Moveable not_in container.opts {
        container.x = x
        container.y = y
        container.zindex = zindex
    }
    ww, wh := get_window_size()
    if .Resizable_W not_in container.opts {
        container.w = min(ww - x, w)
    }
    if .Resizable_H not_in container.opts {
        container.h = min(wh - y, h)
    }
    container.opts = opts

    layout_push_floating(.Column, x + container.scroll_offset.x, y + container.scroll_offset.y, padding = padding, size = container.w)
    append(&global_container_stack, container)
    end_clip()
    return container
}

container_pop_floating :: proc() -> ^Container {
    layout    := layout_pop_floating()
    container := get_container()

    container.content_w = layout.w
    container.content_h = layout.h
    ww, wh := get_window_size()
    if container.w == FIT_CONTENT_WIDTH && .Resizable_W not_in container.opts {
        container.w = min(ww - container.x, container.content_w)
    }
    if container.h == FIT_CONTENT_HEIGHT && .Resizable_H not_in container.opts {
        container.h = min(wh - container.y, container.content_h)
    }

    begin_clip(container.x, container.y, container.w, container.h)

    pop(&global_container_stack)
    return container
}

container_push :: proc(id: Id, w, h: f32, padding := Padding{}, opts := Container_Opts{}) -> ^Container {
    layout := get_layout()
    w := w if w == FIT_CONTENT_WIDTH else compute_layout_item_width(w)
    h := h if h == FIT_CONTENT_HEIGHT else compute_layout_item_height(h)
    return container_push_floating(id, layout.xoffset, layout.yoffset, w, h, 0, padding, opts)
}

container_pop :: proc() -> ^Container {
    container := container_pop_floating()
    layout_update(container.w, container.h)
    return container
}

// pane ////////////////////////////////////////////////////////////////////////

//
// Panes are the base of grouped components: they allow to change the
// background color, handle scrolling, ...
//

pane_end :: proc(
    w               : f32 = FIT_CONTENT_WIDTH,
    h               : f32 = FIT_CONTENT_HEIGHT,
    bg_color        : rl.Color = {},
    border_color    : Border_Data(rl.Color) = {},
    border_thickness: Border_Data(f32) = {},
    padding         : Padding = {},
    opts            : Container_Opts = {},
    loc := #caller_location,
) {
    id := get_id(loc)

    // update border to layout
    layout := get_layout()
    layout.w += border_thickness.r
    layout.h += border_thickness.b
    layout.xoffset += border_thickness.r
    layout.yoffset += border_thickness.b

    container := container_pop()

    scrollbars(id, container.x, container.y, container.w, container.h, container.content_w, container.content_h, &container.scroll_offset, global_hot_container_id == id)

    draw_rect(container.x,                                    container.y,                                    border_thickness.l, container.h,        border_color.l)
    draw_rect(container.x + container.w - border_thickness.r, container.y,                                    border_thickness.r, container.h,        border_color.r)
    draw_rect(container.x,                                    container.y,                                    container.w,        border_thickness.t, border_color.t)
    draw_rect(container.x,                                    container.y + container.h - border_thickness.b, container.w,        border_thickness.b, border_color.b)
    draw_rect(container.x,                                    container.y,                                    container.w,        container.h,        bg_color)

    // TODO: this works but it is easy to get defocused
    // TODO: it would be nice to communicate the new size to children containers (may require extra option flags that we add automatically like fit parent size)
    // handle resize if needed
    if .Resizable_W in opts && global_mouse_left_down && is_region_hovered(container.x + container.w - 1, container.y, 3, container.h) {
        container.w += global_mouse_motion.x
    }
    if .Resizable_H in opts && global_mouse_left_down && is_region_hovered(container.x, container.y + container.h - 1, container.w, 3) {
        container.h += global_mouse_motion.y
    }
}

// TODO: this could be resizable?
// TODO: we should be able to configure the column layout through the pane arguments

@(deferred_in=pane_end)
pane :: proc(
    w               : f32 = FIT_CONTENT_WIDTH,
    h               : f32 = FIT_CONTENT_HEIGHT,
    bg_color        : rl.Color = {},
    border_color    : Border_Data(rl.Color) = {},
    border_thickness: Border_Data(f32) = {},
    padding         : Padding = {},
    opts            : Container_Opts = {},
    loc := #caller_location,
) -> bool {
    id := get_id(loc)

    container := container_push(id, w, h, padding, opts)

    layout := get_layout()
    layout.w += border_thickness.l
    layout.h += border_thickness.t
    layout.xoffset += border_thickness.l
    layout.yoffset += border_thickness.t
    return true
}

// tabs ////////////////////////////////////////////////////////////////////////

// TODO

// window //////////////////////////////////////////////////////////////////////

// TODO: popup and dragable windows?
// TODO: the window should be a pane + a window header (the pane will
//       handle the resize, the header will handle the window drag)

// component utility functions /////////////////////////////////////////////////

is_region_hovered :: proc(x, y, w, h: f32) -> bool {
    xb := x
    xe := x + w
    yb := y
    ye := y + h
    mx := global_mouse_position.x
    my := global_mouse_position.y
    return (xb <= mx && mx < xe) && (yb <= my && my < ye)
}

//
// Logic for clickable components
//
is_component_clicked :: proc(id: Id, x, y, w, h: f32) -> (clicked: bool) {
    if global_active_id == 0 || global_active_id == id {
        if is_region_hovered(x, y, w, h) {
            global_hot_id = id
        }
        if global_mouse_left_down {
            if global_hot_id == id {
                global_active_id  = id
                global_focus_flag = true
            }
        } else if global_active_id == id {
            global_active_id  = 0
            global_focus_flag = false
            if global_hot_id == id {
                clicked = true
            }
        }
    }
    return
}

// text ////////////////////////////////////////////////////////////////////////

text_floating :: proc(x, y, w, h: f32, content: string, color := style_ui.text_color, loc := #caller_location) {
    end_clip()
    draw_text(content, x, y, color)
    begin_clip(x, y, w, h)
}

text :: proc(content: string, color := style_ui.text_color, loc := #caller_location) {
    layout := get_layout()
    text_size := measure_text(content)
    text_floating(layout.xoffset, layout.yoffset, text_size.x, text_size.y, content, color, loc)
    layout_update(text_size.x, text_size.y)
}

textf :: proc(f: string, data: ..any, color := style_ui.text_color, loc := #caller_location) {
    content := fmt.aprintf(f, ..data, allocator = context.temp_allocator)
    text(content, color, loc)
}

// image ///////////////////////////////////////////////////////////////////////

// TODO

// button //////////////////////////////////////////////////////////////////////

button_floating :: proc(x, y, w, h: f32, label: string, style := style_button, loc := #caller_location) -> (clicked: bool) {
    id := get_id(loc)

    clicked = is_component_clicked(id, x, y, w, h)
    color := style.color
    if global_active_id == id do color = style.pressed_color
    else if global_hot_id == id do color = style.hover_color

    // text
    text_size := measure_text(label)
    text_x := x + (w - text_size.x) / 2
    text_y := y + (h - text_size.y) / 2
    draw_text(label, text_x, text_y, style.text_color)

    draw_base(x, y, w, h, style.border_thickness, style.corner_radius, color, style.border_color)

    // return if the button has been clicked
    return clicked
}

button_label :: proc(label: string, w: Maybe(f32) = nil, h: Maybe(f32) = nil, style := style_button, loc := #caller_location) -> (clicked: bool) {
    layout := get_layout()
    text_size := measure_text(label)
    padding := style.padding
    w := w.? or_else compute_layout_item_width(text_size.x + padding.l + padding.r)
    h := h.? or_else compute_layout_item_height(text_size.y + padding.t + padding.b)
    if w > 0 && h > 0 {
        clicked = button_floating(layout.xoffset, layout.yoffset, w, h, label, style, loc)
    }
    layout_update(w, h)
    return clicked
}

// TODO: button_icon (not sure how to handle icon pack yet)

button :: proc{
    button_label
}

// checkbox ////////////////////////////////////////////////////////////////////

checkbox_floating :: proc(x, y, w, h: f32, label: string, checked: ^bool, style := style_checkbox, loc := #caller_location) -> (clicked: bool) {
    id       := get_id(loc)
    box_size := style_ui.font_size

    clicked = is_component_clicked(id, x, y, box_size, box_size)

    if clicked {
        checked^ = !(checked^)
    }

    draw_rect(x,                                   y,                                   box_size,             CHECKBOX_BORDER_SIZE, style.box_color)
    draw_rect(x,                                   y,                                   CHECKBOX_BORDER_SIZE, box_size,             style.box_color)
    draw_rect(x,                                   y + box_size - CHECKBOX_BORDER_SIZE, box_size,             CHECKBOX_BORDER_SIZE, style.box_color)
    draw_rect(x + box_size - CHECKBOX_BORDER_SIZE, y,                                   CHECKBOX_BORDER_SIZE, box_size,             style.box_color)
    if checked^ {
        draw_rect(x + 4, y + 4, box_size - 8, box_size - 8, style.box_color)
    }
    draw_text(label, x + box_size + CHECKBOX_LABEL_SPACING, y, style.label_color)

    return clicked
}

checkbox :: proc(label: string, checked: ^bool, style := style_checkbox, loc := #caller_location) -> (clicked: bool) {
    layout    := get_layout()
    text_size := measure_text(label)
    assert(text_size.y == style_ui.font_size)
    w := style_ui.font_size + CHECKBOX_LABEL_SPACING + text_size.x
    h := style_ui.font_size
    clicked = checkbox_floating(layout.xoffset, layout.yoffset, w, h, label, checked, style, loc)
    layout_update(w, h)
    return clicked
}

// slider //////////////////////////////////////////////////////////////////////

slider_floating :: proc(x, y, w, h: f32, lower_bound, upper_bound: $T, value: ^T, style := style_slider, loc := #caller_location) -> (updated: bool) {
    id := get_id(loc)
    value_range := cast(f32)(upper_bound - lower_bound)

    if global_active_id == 0 || global_active_id == id {
        if rl.CheckCollisionPointRec(global_mouse_position, {x, y, w, h}) {
            global_hot_id = id
            if global_mouse_left_down {
                global_active_id = id
            }
        }
    }

    // space for the thumb to move
    track_width := w - style.thumb_width - 2*style.border_thickness

    if global_active_id == id {
        ratio := clamp(global_mouse_position.x - x, 0, track_width) / track_width
        new_value := cast(T)(ratio * value_range)
        updated = new_value != value^
        value^ = new_value
    }

    // thumb
    tw := style.thumb_width
    th := style.thumb_height
    tx := x + style.border_thickness + track_width * (cast(f32)value^ / value_range)
    ty := y + (h - th)/2
    draw_rect(tx, ty, tw, th, style.thumb_color)

    // bar
    bw := w
    bh := style.bar_height + 2*style.border_thickness
    bx := x
    by := y + (h - bh)/2
    draw_base(bx, by, bw, bh, style.border_thickness, 0, style.bar_color, style.border_color)
    return
}

slider :: proc(lower_bound, upper_bound: $T, value: ^T, w: Maybe(f32) = nil, h: Maybe(f32) = nil, style := style_slider, loc := #caller_location) -> (updated: bool) {
    layout := get_layout()
    w := w.? or_else compute_layout_item_width(DEFAULT_SLIDER_WIDTH + 2*style.border_thickness)
    h := h.? or_else compute_layout_item_height(max(style.thumb_height, style.bar_height + 2*style.border_thickness))
    updated = slider_floating(layout.xoffset, layout.yoffset, w, h, lower_bound, upper_bound, value, style, loc)
    layout_update(w, h)
    return
}

// header //////////////////////////////////////////////////////////////////////

header_end :: proc() {
    layout_pop()
}

@(deferred_none=header_end)
header :: proc(label: string, opened: ^bool, level := 0, w: Maybe(f32) = nil, loc := #caller_location) -> bool {
    id := get_id(loc)

    layout      := get_layout()
    style       := style_header[level]
    symbol      := style.openned_symbol if opened^ else style.closed_symbol
    label_size  := measure_text(label)
    symbol_size := measure_text(symbol)
    width       := w.? or_else compute_layout_item_width(label_size.x + HEADER_SYMBOL_SPACING + symbol_size.x + style.padding.l + style.padding.r + 2*style.border_thickness)
    height      := compute_layout_item_height(max(label_size.y, symbol_size.y) + style.padding.t + style.padding.b + 2*style.border_thickness)
    x, y, w, h  := layout.xoffset, layout.yoffset, width, height

    layout_push(.Column, size = width, padding = style.padding);

    // update globals
    if is_component_clicked(id, x, y, w, h) {
        opened^ = !opened^
    }

    {
        color := style.color
        if global_active_id == id do color = style.pressed_color
        else if global_hot_id == id do color = style.hover_color

        // text
        label_x := x + style.padding.l
        label_y := y + (h - label_size.y) / 2
        draw_text(label, label_x, label_y, style.text_color)

        // symbol
        symbol_x := x + (w - symbol_size.x - style.padding.r)
        symbol_y := y + (h - symbol_size.y) / 2
        draw_text(symbol, symbol_x, symbol_y, style.text_color)

        draw_base(x, y, w, h, style.border_thickness, 0, color, style.border_color)
    }

    layout_update(width, height)
    return opened^
}

// text input //////////////////////////////////////////////////////////////////

text_input_floating :: proc(x, y, w, h: f32, builder: ^strings.Builder, style := style_text_input, loc := #caller_location) -> (submitted: bool) {
    @(static) scroll_xoffset : f32 = 0 // used to scroll the text when it goes out of the box
    id := get_id(loc)
    focused: bool

    // determine state
    if global_active_id == 0 || global_active_id == id {
        if rl.CheckCollisionPointRec(global_mouse_position, rl.Rectangle{x, y, w, h}) {
            global_hot_id = id
        }
        if global_mouse_left_down {
            if global_hot_id == id {
                // take or keep focus if hovered and clicked
                global_active_id  = id
                global_focus_flag = true
                scroll_xoffset = 0
                edit.begin(&global_edit_state, cast(u64)id, builder)
            } else if global_active_id == id {
                // lose focus if click happens outside of the edit box
                global_focus_flag = false
                scroll_xoffset = 0
                defer edit.end(&global_edit_state)
            }
        }
    }
    focused = global_active_id == id

    // get inputs
    // NOTE: since the edit state holds the id (which is non 0 when the text
    //       box is focused), we could technically move this elsewhere (to
    //       group event handling)
    if focused {
        command: edit.Command
        shift  := rl.IsKeyDown(.LEFT_SHIFT)

        if rl.IsKeyDown(.LEFT_CONTROL) {
            switch {
            case rl.IsKeyPressed(.LEFT)     : command = .Select_Word_Left  if shift else .Word_Left
            case rl.IsKeyPressed(.RIGHT)    : command = .Select_Word_Right if shift else .Word_Right
            case rl.IsKeyPressed(.BACKSPACE): command = .Delete_Word_Left
            case rl.IsKeyPressed(.DELETE)   : command = .Delete_Word_Right
            case rl.IsKeyPressed(.A)        : global_edit_state.selection = {0, len(builder.buf[:])}
            case rl.IsKeyPressed(.V)        : fmt.println("TODO: paste")
            case rl.IsKeyPressed(.Z)        : command = .Undo
            case rl.IsKeyPressed(.Y)        : command = .Redo
            case rl.IsKeyPressed(.C) && edit.has_selection(&global_edit_state): fmt.println("TODO: copy")
            }
        } else {
            // TODO: we need to handle the mouse as well
            switch {
            case rl.IsKeyPressed(.LEFT)     : command = .Select_Left  if shift else .Left
            case rl.IsKeyPressed(.RIGHT)    : command = .Select_Right if shift else .Right
            case rl.IsKeyPressed(.HOME)     : command = .Select_Start if shift else .Start
            case rl.IsKeyPressed(.END)      : command = .Select_End   if shift else .End
            case rl.IsKeyPressed(.BACKSPACE): command = .Backspace
            case rl.IsKeyPressed(.DELETE)   : command = .Delete
            case rl.IsKeyPressed(.ENTER):
                submitted = true
                global_active_id  = 0
                global_focus_flag = false
                scroll_xoffset = 0
            case:
                // TODO: it would be more efficient to collect the keys first before inserting
                for {
                    c := rl.GetCharPressed()
                    if c == 0 do break
                    edit.input_rune(&global_edit_state, c)
                }
            }
        }
        edit.perform_command(&global_edit_state, command)
    }

    // text
    content   := strings.to_string(builder^)
    selection := global_edit_state.selection
    text_x := x + style.padding.l + TEXT_INPUT_BORDER_THICKNESS
    text_y := y + style.padding.t + TEXT_INPUT_BORDER_THICKNESS

    end_clip()
    if focused {
        // update the scroll offset
        {
            text_before_caret_size := measure_text(content[:selection[0]])
            caret_pos := text_before_caret_size.x + scroll_xoffset
            if caret_pos < 0 {
                scroll_xoffset = -text_before_caret_size.x
            } else if caret_pos > (w - TEXT_INPUT_CARET_SIZE) {
                scroll_xoffset = (w - TEXT_INPUT_CARET_SIZE) - text_before_caret_size.x
            }
            text_x += scroll_xoffset
        }

        if edit.has_selection(&global_edit_state) {
            sb := selection[0] // selection begin
            se := selection[1] // selection end
            if sb > se do sb, se = se, sb

            text_before_selection := string(content[:sb])
            text_selected         := string(content[sb:se])
            text_after_selection  := string(content[se:])
            selection_size        := measure_text(text_selected)

            draw_text(text_before_selection, text_x, y, style.selected_text_color)
            text_x += measure_text(text_before_selection).x

            draw_text(text_selected, text_x, text_y, style.selected_text_color)
            draw_rect(text_x, text_y, selection_size.x, style_ui.font_size, style.selection_color)
            text_x += measure_text(text_selected).x

            draw_text(text_after_selection, text_x, text_y, style.text_color)
        } else {
            // no selection but focused: draw text and caret
            caret_index := clamp(selection[0], 0, len(content))
            text_size := measure_text(content[:caret_index])
            draw_rect(text_x + text_size.x, text_y, TEXT_INPUT_CARET_SIZE, style_ui.font_size, style.caret_color)
            draw_text(content, text_x, text_y, style.text_color)
        }
    } else {
        // not focused, draw text
        draw_text(content, text_x, text_y, style.text_color)
    }

    color := style.idle_background_color
    if focused do color = style.focused_background_color
    draw_base(x, y, w, h, TEXT_INPUT_BORDER_THICKNESS, 0, color, style.border_color)

    begin_clip(x, y, w, h)
    return
}

text_input :: proc(builder: ^strings.Builder, w: Maybe(f32) = nil, h: Maybe(f32) = nil, style := style_text_input, loc := #caller_location) -> (submitted: bool) {
    layout := get_layout()
    text_size := measure_text(strings.to_string(builder^))
    w := w.? or_else compute_layout_item_width(text_size.x + style.padding.l + style.padding.r + 2*TEXT_INPUT_BORDER_THICKNESS)
    h := h.? or_else compute_layout_item_height(style_ui.font_size + style.padding.t + style.padding.b + 2*TEXT_INPUT_BORDER_THICKNESS)
    submitted = text_input_floating(layout.xoffset, layout.yoffset, w, h, builder, style, loc)
    layout_update(w, h)
    return
}

// scrollbars //////////////////////////////////////////////////////////////////

scrollbars :: proc(id: Id, x, y, w, h, content_w, content_h: f32, scroll_offset: ^[2]f32, hot: bool) {
    has_horizontal_scrollbar := content_w > w
    has_vertical_scrollbar := content_h > h
    container_focused := global_hot_container_id == id

    // vertical scrollbar
    if has_vertical_scrollbar {
        sb_x := x + w - style_scrollbar.size
        sb_y := y
        sb_w := style_scrollbar.size
        sb_h := h if !has_horizontal_scrollbar else h - style_scrollbar.size

        ratio       := sb_h / content_h
        thumb_size  := h*ratio
        scroll_step := 1/ratio
        if thumb_size < SCROLLBAR_MIN_THUMB_SIZE {
            scroll_step = ((sb_h - thumb_size) / (sb_h - SCROLLBAR_MIN_THUMB_SIZE)) / ratio
            thumb_size  = SCROLLBAR_MIN_THUMB_SIZE
        }
        thumb_pos   := sb_y - ratio*scroll_offset.y
        thumb_color := style_scrollbar.thumb_idle_color

        // scrollbar click
        if is_region_hovered(sb_x, thumb_pos, style_scrollbar.size, thumb_size) {
            // TODO: handle the click on the track (move thumb to mouse)
            // TODO: when the thumb is clicked, we should allow the mouse
            //       to go everywhere as long as the left button is
            //       pressed
            global_hot_id = id
            if global_mouse_left_down {
                global_active_id = id
                thumb_color = style_scrollbar.thumb_clicked_color
                scroll_offset.y -= scroll_step * global_mouse_motion.y
            } else {
                thumb_color = style_scrollbar.thumb_hovered_color
            }
        }

        // mouse wheel action
        if container_focused {
            scroll_offset.y += 10 * rl.GetMouseWheelMoveV().y
        }

        // make sure the scroll offset is in bound
        max_scroll_offset := content_h - h
        scroll_offset.y = clamp(scroll_offset.y, -max_scroll_offset, 0)

        // draw
        draw_rect(sb_x, thumb_pos, style_scrollbar.size, thumb_size, thumb_color)
        draw_rect(sb_x, sb_y, sb_w, sb_h, style_scrollbar.track_color)
    }

    // horizontal scrollbar
    if has_horizontal_scrollbar {
        // TODO
    }
}
