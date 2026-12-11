//! Event controllers of GTK 4: gestures (`GtkGesture`) and key events (`GtkEventControllerKey`).
//! A controller belongs to the widget it is added to (`gtk_widget_add_controller`).
//!
//! Signals, through `g_signal_connect_data` of `gtk/gobject.zig`: `pressed`, `released`, `stopped` of `GtkGestureClick`;
//! `key-pressed`, `key-released` of `GtkEventControllerKey`.

pub const EventController = opaque {};
pub const Gesture = opaque {};
pub const GestureSingle = opaque {};
pub const GestureClick = opaque {};
pub const EventControllerKey = opaque {};

pub const PropagationPhase = enum(c_int) { none, capture, bubble, target };

/// Any controller seen as `*EventController`.
pub fn asController(controller: anytype) *EventController {
    return @ptrCast(controller);
}

pub extern fn gtk_event_controller_set_propagation_phase(controller: *EventController, phase: PropagationPhase) void;
pub extern fn gtk_event_controller_get_propagation_phase(controller: *EventController) PropagationPhase;

/// `button` 0 is any button, 1 the primary, 2 the middle, 3 the secondary.
pub extern fn gtk_gesture_single_set_button(gesture: *GestureSingle, button: c_uint) void;
pub extern fn gtk_gesture_single_get_button(gesture: *GestureSingle) c_uint;
pub extern fn gtk_gesture_single_get_current_button(gesture: *GestureSingle) c_uint;
pub extern fn gtk_gesture_single_set_exclusive(gesture: *GestureSingle, exclusive: c_int) void;
pub extern fn gtk_gesture_set_state(gesture: *Gesture, state: c_int) c_int;

pub extern fn gtk_gesture_click_new() *GestureClick;

pub extern fn gtk_event_controller_key_new() *EventControllerKey;
