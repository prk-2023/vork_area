
# GUI Application building fundamentals:

## Application life-cycle & Event loop:

When launched a GUI application must remain alive and respond to the interactions:
Unlike regular programs (CLI) we can not start from `main()` from top run to bottom to exit. 

Instead GUI programs uses a lifecycle:

1. Initialize application:
    Create application state, windows, resources.

2. create window and UI:
    Construct widgets and initial layout.

3. Event Loop: ( Run Continuously )
    Wait for an event ->
        Process event ->
            Update application state -> 
                Update layout / render if required -> 
                    Repeat.

4. shutdown:
    Release resources and terminate the program.


### Event:

- Its something that happens and that the application may need to respond to.
  
  | Event  | Meaning |
  | :--- | :--- | 
  | MouseClick     | User clicks something  |
  | KeyPress       | User presses a key     |
  | WindowResized  | Window dimensions change |
  | MouseMoved     | Mouse pointer moves |
  | WindowClose    | User requests window closure |
  | Timer          | A scheduled timer fires  |

A GUI framework receives events from the OS and dispatches them to the appropriate parts of the app.

Example:
```text
    User clicks Save
           |
           v
    Operating System
           |
           v
    GUI Event Loop
           |
           v
    Event Dispatcher
           |
           v
    Save Button Handler
           |
           v
        Save File
```

Notice that the Save button doesn't continuously check whether the user clicked it.

Instead, the framework delivers an event when the click occurs.

This is called **event-driven programming**.

### Blocking versus non-blocking event loops

Consider this simplified event loop:

```C 
    loop {
        let event = wait_for_event();
        
        handle_event(event);
    }
```

There are two important ideas here.

- `wait_for_event()` waits until something happens.

- `handle_event()` processes the event.

A good GUI event loop generally shouldn't waste CPU resources constantly checking for events.

A bad approach would be as below:

```C 
    loop {
        if mouse_clicked() {
            handle_click();
        }
    }
```

This is busy waiting or polling. It can consume CPU even when the user isn't interacting with the app.
A proper event loop can sleep while waiting for events.

### A Rust mental model

Let's create a tiny conceptual example without a GUI framework.

```rust 
enum Event {
    MouseClick,
    KeyPress(char),
    WindowClose,
}

struct App {
    running: bool,
}

impl App {
    fn handle_event(&mut self, event: Event) {
        match event {
            Event::MouseClick => {
                println!("Mouse clicked");
            }
            Event::KeyPress(c) => {
                println!("Key pressed: {c}");
            }
            Event::WindowClose => {
                self.running = false;
            }
        }
    }
}

```
The important part is the separation:
    - Event describes what happened.
    - App stores application state.
    - `handle_event()` defines how the application responds.

This separation will become extremely useful when learning widget trees, state management, and GPUI.

---

Python's Tkinter uses the same fundamental event-driven architecture. `mainloop()`, widgets, and callbacks.

```py 
import tkinter as tk
import sys;

root = tk.Tk()

button = tk.Button(
    root,
    text="Click me",
    command=lambda: print("Clicked!i Closing the app")
   # command=lambda: sys.exit()
)
qbutton = tk.Button(
    root,
    text="Close",
    command=lambda: sys.exit()
)

button.pack()
qbutton.pack()

root.mainloop()
```

- That `root.mainloop()` is essentially where Tkinter's event loop takes over.


The Key idea is to understand what happens from application startup until termination:

```text 
    Application Start
           |
           v
    Initialization
           |
           v
    Create Window
           |
           v
       Create UI
           |
           v
       Event Loop
           |
           +---- Receive Input
           |
           +---- Process Events
           |
           +---- Update State
           |
           +---- Render
           |
           +---- Wait for Events
           |
           v
    Application Shutdown
```

And think
- What is an event loop?
- Why do GUI applications usually have a main thread?
- What happens when the application is idle?
- What causes a new frame to be rendered?
- What happens when a window is resized?
- What happens when the application is blocked?

These are foundational concepts. They are applicable to `GPUI`, `GTK`, `Qt`, `egui`, `Flutter`, and most GUI 
frameworks.

---


## Widget Trees & Component Composition

###  What is a widget?
A widget is a fundamental building block of a graphical user interface.

Examples are :
    - A button 
    - Text input 
    - Label 
    - Checkbox.

Widgets generally has some combination of :
- Visual representation.
- Internal state 
- Layout properties
- Event handling 
- Child widgets.
Not every widget needs all the above five. Ex a Label might have interactive state or children.

#### Widget Trees and composition:

A GUI is generally structured as a hierarchy.

Markdown application could look like :
```
+-------------------------------------------+
        main window 
 --------------------------------------------
 Side bar    |  Editor 
 Notes list  | Markdown content 
 --------------------------------------------
 Note Item   | Toolbar/editor/ preview 
+-------------------------------------------+
```
The entire app can be built as one big Widget, but that would be difficult to maintain.
Instead its divided into small components. 

And this same interface can be represented as a tree ( **Widget Tree** )

```text 
+---------------------------------------------------+
|  | Main container                               | |
|  | horizontal layout                            | |
|                                                   |
|  |sidebar         | |Editor panel               | |
|                                                   |
|  |Notes header    | | Editor header             | |
|  |----------------| | ------------------------- | |
|  |Note item1      | | Text editor               | |
|  |Note item2      |                               |
|  |Note item3      |                               |
+---------------------------------------------------+
```


This is a tree as widgets have parent child relationship.

ex:
- The Application Window contains the Main Container.
- The Main Container contains the Sidebar and Editor Panel.
- The Sidebar contains the Notes Header and Note Items.
- The Editor Panel contains the Editor Header and Text Editor.

The parent-child relationship determines the structure of the interface.

##### Parent and child responsibilities

A parent widget is not necessarily responsible for implementing the internal behavior of its children.

For example, the Main Container might only determine how its children are positioned.

The Sidebar handles note navigation.

The Editor handles text editing.

This separation gives us component composition.

Think of it like ordinary Rust composition:

```rust 
struct Application {
    sidebar: Sidebar,
    editor: Editor,
}

struct Sidebar {
    notes: Vec<Note>,
}

struct Editor {
    content: String,
}

struct Note {
    title: String,
    content: String,
}
```

These structures describe ownership and data organization, not a complete GUI implementation.
But they illustrate an important architectural idea:

Build complex interfaces by composing smaller, focused pieces.

##### Widget tree versus Rust ownership tree

This distinction is particularly important.

They are related, but they aren't necessarily the same thing.

| Widget tree | Ownership tree |
| :--- | :--- |
| Describes UI hierarchy             | Describes ownership of values |
| Determines parent-child composition| Determines who owns data      |
| Helps organize layout and event routing | Enforces memory safety   |
| Framework-specific structure | Rust language concept               |

A parent UI component might display information owned by a shared application model.

The widget hierarchy does not automatically dictate where all application data must live.

This becomes especially relevant when we study state management.

#### Composition in practice

Let's consider a conceptual Rust implementation:

```rust 
struct Button {
    text: String,
}

struct Sidebar {
    title: String,
    add_button: Button,
}

struct Editor {
    content: String,
}

struct MainView {
    sidebar: Sidebar,
    editor: Editor,
}
```

We compose small components into larger ones.

The `MainView` doesn't need to know how the Button draws itself.

It only needs to know that it contains a Sidebar and an Editor.

This is the foundation of component-based UI architecture.

##### How this relates to GPUI

**GPUI** has an interesting distinction that we'll explore when we get there:

- Views: Represent application-level UI and behavior.
- Elements: Represent lower-level UI structure and rendering.

You should not assume that every node in a **GPUI** UI hierarchy is simply a Rust struct containing other Rust
structs.

**GPUI** has its own composition, rendering, and entity-management mechanisms.

To start, remember the conceptual foundation:

- Break a UI into smaller components.
- Organize components into a hierarchy.
- Give each component a focused responsibility.
- Compose components to create complex interfaces.

---

Next: 
Layout Systems:
- Why GUI frameworks need layout engines.
- **Flexbox** and horizontal/vertical layouts.
- Main axis and cross axis.
- Constraints and available space.
- Fixed, flexible, and intrinsic sizing.
- How parent dimensions influence child dimensions.

Important question to keep in mind: 
When a window is resized, how does the GUI framework decide where every widget should go and how large it
should become?

--- 

## Layout Systems:

How does GUI framework decide the size and position of every widget?

For the above editor the layout problems would be:
- How wide should the sidebar be?
- Should the editor occupy the remaining space ?
- What happens when windows become smaller?
- Should the status bar always stay at the bottom?
- what if the text becomes larger?

### Layout system:

Layout system is responsible for calculating the size and position of the UI elements.

Generally it considers:
- Available space.
- Parent dimensions.
- Child sizing requirements.
- Layout direction.
- Padding and spacing.
- Alignment constraints.

The layout engine calculates rectangles for UI elements.

A rectangle typically contains:

```rust 
struct Rect {           // Window: 
    x: f32,             // x = 0
    y: f32,             // y = 0 
    width: f32,         // width = 1200 
    height: f32,        // height = 800
}
```

The layout engine determines where each child rectangle should be placed inside this window.

### Three fundamental sizing strategies

Before learning **Flexbox**, understand these three sizing strategies.

A. Fixed sizing:

An element has a predefined size.

```rust 
struct Sidebar {      // Ex: Sidebar width = 250px
    width: f32,
}
```

Regardless of the available space, the sidebar tries to remain 250 pixels wide, subject to the framework's
constraints.

B. Flexible sizing

An element consumes available remaining space.

```text 
Window width = 1200px

Sidebar = 250px
Editor  = Remaining space

Editor = 950px
```

If the window becomes 1400px:

```text 
Sidebar = 250px
Editor  = 1150px
```

C. Intrinsic sizing
An element derives its size from its content or natural requirements.

For example:
```text 
Button: [ Save ]
```
The button needs enough width to accommodate its text, plus padding.

If the text changes to Save Document, the button might become wider.

This is intrinsic sizing.


The above Fixed, Flexible and Intrinsic sizing strategies are not mutually exclusive, the layout engine can
combine them.

### Understanding Flexbox:

**Flexbox** is a layout model that arranges children along an axis.

It is especially useful for building application interfaces.

There are two primary directions:

- Row: Arrange children horizontally.

- Column: Arrange children vertically.

Row layout
Imagine:
```text 
+-----------------------------------------+
| Sidebar | Editor           | Inspector  |
+-----------------------------------------+
```

```
Flex direction: Row
[  A  ][     B      ][  C   ]


Horizontal arrangement. Flexible proportions: 1 : 2 : 1.
```


Column layout
Imagine:
```text 
+-------------------------+
| Header                  |
+-------------------------+
|                         |
| Content                 |
|                         |
+-------------------------+
| Footer                  |
+-------------------------+
```
The important terminology:

| Term | Meaning |
| --- | --- |
| Main axis  | Direction in which children are arranged   |
| Cross axis | Direction perpendicular to the main axis   |
| Justify    | Alignment/distribution along the main axis |
| Align      | Alignment along the cross axis             |

For a row:

- Main axis = horizontal.
- Cross axis = vertical.

For a column:

- Main axis = vertical.
- Cross axis = horizontal.

This distinction is extremely important.


### Justify and Align

Consider a horizontal row with three buttons.
How should they be positioned?
Justify controls their distribution along the main axis.

Common values:

| Value | Behavior |
| --- | --- |
| Start | Place children at the beginning |
| Center | Center children  |
| End | Place children at the end |
| Space Between | Distribute free space between children |
| Space Around | Distribute space around children |
| Space Evenly | Distribute equal spacing between and around children | 


**Align controls positioning along the cross axis**.

For a row, it controls vertical alignment.

For a column, it controls horizontal alignment.

For example, imagine a toolbar:
```text 
+--------------------------------------+
| Save       Search         Settings   |
+--------------------------------------+
```

We might want all buttons vertically centered even if they have different heights.

That's cross-axis alignment.

### Constraints: The most important concept

Now let's go a little deeper.

A layout engine doesn't simply tell every widget:

"Your width is 200px."

Instead, it often communicates constraints.

For example:
```text 
Parent gives child:

Minimum width: 100px
Maximum width: 400px

Minimum height: 50px
Maximum height: 300px

```

The child must determine an appropriate size within those constraints.
A simplified Rust representation:
```rust 
struct Constraints {
    min_width: f32,
    max_width: f32,
    min_height: f32,
    max_height: f32,
}
```


A child might calculate its desired size:

```rust 
struct Size {
    width: f32,
    height: f32,
}

fn constrain(
    desired: Size,
    constraints: Constraints,
) -> Size {
    Size {
        width: desired.width.clamp(
            constraints.min_width,
            constraints.max_width,
        ),
        height: desired.height.clamp(
            constraints.min_height,
            constraints.max_height,
        ),
    }
}
```

This is a simplified illustration, not a complete production layout algorithm.

The important idea is:

A child doesn't always get the size it wants. It must respect the constraints imposed by its parent.

This is particularly important when dealing with nested layouts.

Example: Nested constraints

```
Window: 1200px wide
   |
   v
Main Container: 1200px
   |
   +---- Sidebar: 250px
   |
   +---- Editor: Remaining space
                 |
                 +---- Toolbar
                 |
                 +---- Text Area
```

Each parent determines the available space for its children.

This is why layout systems are often hierarchical.

### A practical Rust layout model

Let's build a simplified conceptual representation of our application.

```rust 
enum Direction {
    Row,
    Column,
}

enum SizeMode {
    Fixed(f32),
    Flex(f32),
    Intrinsic,
}

struct Layout {
    direction: Direction,
    width: SizeMode,
    height: SizeMode,
    children: Vec<Layout>,
}
```


We can describe our application:

```rust 
let app_layout = Layout {
    direction: Direction::Column,
    width: SizeMode::Flex(1.0),
    height: SizeMode::Flex(1.0),
    children: vec![
        Layout {
            direction: Direction::Row,
            width: SizeMode::Flex(1.0),
            height: SizeMode::Flex(1.0),
            children: vec![
                Layout {
                    direction: Direction::Column,
                    width: SizeMode::Fixed(250.0),
                    height: SizeMode::Flex(1.0),
                    children: vec![],
                },
                Layout {
                    direction: Direction::Column,
                    width: SizeMode::Flex(1.0),
                    height: SizeMode::Flex(1.0),
                    children: vec![],
                },
            ],
        },
    ],
};

```

### How this relates to GPUI

**GPUI** has its own layout and element system.

Some concepts you'll encounter include:

- `div()` :  a fundamental building block for composing UI.
- **Flexbox** style layout properties.
- Width and height constraints.
- Padding and margins.
- Alignment and justification.
- Child element composition.

For example, a **GPUI** layout might conceptually look like:

```rust
div()
    .flex()
    .flex_row()
    .child(
        div()
            .w(px(250.0))
    )
    .child(
        div()
            .flex_1()
    )
```

The exact APIs and imports will be explored when we start **GPUI**.

The key takeaway is that the layout concepts you just learned transfer directly.

---
Next:

State Management:

- What application state actually means.
- Local state versus shared state.
- Why changing a Rust variable doesn't automatically update the UI.
- Reactive programming and UI updates.
- State ownership and synchronization.
- How GUI frameworks detect changes and trigger rendering.

We'll use our Markdown note-taking application as the running example.
One question to think about before the next lesson:

Suppose you click a note in the sidebar. How does the editor know that it should display the newly selected
note?

That's the central problem state management solves.

-=-=-=-=-=-=-=----


Great\! We've now covered the three structural foundations of GUI development:

- Event loops — how applications respond to events.
- Widget trees — how interfaces are composed.
- Layout systems — how elements are positioned and sized.

Now we're getting to one of the most important topics in modern GUI frameworks: State Management.

This is especially important for GPUI because understanding state, ownership, and reactive updates will make its architecture much easier to grasp.

# Lesson 4. State Management

## 4.1 What is application state?

Let's use our Markdown note-taking application.

Imagine the user has three notes:

Markdown Notes

Notes

Getting Started

Rust Learning

Project Ideas

Getting Started

Welcome to my notes\!

What information does the application need to remember?

- Which notes exist.
- Which note is currently selected.
- The contents of each note.
- Whether the sidebar is visible.
- Whether the settings window is open.
- Whether the document has unsaved changes.

All of this information represents the application's state.

In simple terms:

> State is the information that describes the current condition of an application.

A Rust representation might look like this:

rust

```rust
struct AppState {
    notes: Vec<Note>,
    selected_note: Option<usize>,
    sidebar_visible: bool,
    settings_open: bool,
}

struct Note {
    title: String,
    content: String,
}
```

For example:

rust

```rust
let state = AppState {
    notes: vec![
        Note {
            title: "Getting Started".into(),
            content: "Welcome!".into(),
        },
        Note {
            title: "Rust Learning".into(),
            content: "Learning ownership.".into(),
        },
    ],
    selected_note: Some(0),
    sidebar_visible: true,
    settings_open: false,
};
```

The state tells us exactly what the application currently looks like logically.

## 4.2 State changes over time

State isn't static.

Imagine the user clicks the second note.

Initially:

text

```text
selected_note = Some(0)
```

After clicking Rust Learning:

text

```text
selected_note = Some(1)
```

The state has changed.

The application should now display the content of the second note.

The important relationship is:

Application State

selected\_note = Some(1)

UI derives its presentation from state

Rendered Interface

Rust Learning appears in the editor

This is a fundamental principle:

The UI should reflect the current application state.

This is the foundation of declarative UI programming.

## 4.3 Imperative UI versus declarative UI

There are two useful ways to think about updating interfaces.

### A. Imperative approach

You explicitly tell the UI what to change.

For example, conceptually:

rust

```rust
fn select_note(index: usize) {
    editor.set_text(
        notes[index].content.clone()
    );

    sidebar.highlight_item(index);
}
```

You're directly manipulating individual UI components.

You need to remember to update every affected component.

Imagine we later add:

- A document title in the toolbar.
- A status bar showing the current note.
- A modified indicator.
- A preview panel.

Now selecting a note requires updating several UI elements.

It's easy to forget one.

### B. Declarative approach

Instead of manually updating individual widgets, you update the state.

The UI is derived from that state.

rust

```rust
fn select_note(state: &mut AppState, index: usize) {
    state.selected_note = Some(index);
}
```

Conceptually, the UI then renders from the updated state:

rust

```rust
fn render(state: &AppState) {
    // Render sidebar using state.notes
    // Highlight state.selected_note
    // Render editor using selected note content
}
```

You describe what the UI should look like for a given state.

The framework handles the necessary UI updates.

Compare the two approaches

Imperative

Update each widget manually

Update editor

Update sidebar

Update toolbar

Declarative

Update application state

Framework derives UI

Affected UI is refreshed

Modern frameworks such as React and GPUI lean heavily on declarative UI concepts, although their implementation details differ.

## 4.4 Local state versus shared state

This is another important distinction.

Not every piece of state belongs to the entire application.

Consider a text input:

text

```text
+----------------------------+
| Search: [Rust GUI       ]  |
+----------------------------+
```

The search text might only be relevant to the search component.

This is local state.

On the other hand, the selected note is relevant to multiple components:

- Sidebar needs to highlight the selected note.
- Editor needs to display its content.
- Toolbar might display its title.
- Status bar might display its word count.

This is shared state.

### Local state

Owned by a particular component.

rust

```rust
struct SearchBox {
    query: String,
}
```

### Shared state

Accessible to multiple parts of the application.

rust

```rust
struct AppState {
    notes: Vec<Note>,
    selected_note: Option<usize>,
}
```

A useful rule:

- Keep state local when only one component needs it.
- Share state when multiple components need to coordinate around it.

Don't make everything global just because it's convenient.

## 4.5 How does Rust ownership fit into state management?

Now we get to something particularly interesting.

In ordinary Rust, ownership determines who owns a value.

Suppose our application has:

rust

```rust
struct App {
    notes: Vec<Note>,
}
```

The `App` owns the notes.

But the Sidebar and Editor both need to access information about those notes.

We have several possibilities:

1. Borrow references.
2. Pass data to components.
3. Use shared ownership with `Rc` or `Arc`.
4. Use framework-specific entity or state management.

For example, a simplified shared ownership model:

rust

```rust
use std::rc::Rc;
use std::cell::RefCell;

struct Note {
    title: String,
}

struct App {
    notes: Rc<RefCell<Vec<Note>>>,
}
```

Here:

- `Rc` allows multiple owners of the same allocation.
- `RefCell` provides interior mutability with runtime borrow checking.

This is useful in some single-threaded GUI designs.

However, it is not a universal solution.

For example, `Rc<RefCell<T>>` isn't thread-safe. A multithreaded design may use `Arc<Mutex<T>>` or another synchronization mechanism.

And importantly, GUI frameworks often provide their own state-management abstractions.

Don't assume that every GPUI entity should be replaced with `Rc<RefCell<T>>`.

We'll understand why when we reach GPUI.

## 4.6 What is reactive programming?

Now let's introduce an important concept.

Suppose the user changes the selected note.

The editor needs to update.

But how does the application know that something changed?

One solution is to explicitly notify the UI whenever state changes.

Another is to use a reactive system.

Reactive programming establishes relationships between data and the things that depend on it.

For example:

text

```text
selected_note
      |
      +------> Sidebar highlight
      |
      +------> Editor content
      |
      +------> Toolbar title
```

When `selected_note` changes, the dependent UI can be refreshed.

This is the basic mental model behind reactive updates.

However, there are different ways to implement reactivity:

- Observable state.
- Signals.
- Subscriptions.
- Dependency tracking.
- Explicit notifications.
- Message-based updates.

Not all GUI frameworks use the same mechanism.

### A practical example

Let's build a tiny reactive-style note selector.

Markdown Notes

Notes

Getting Started

Rust Learning

Project Ideas

## Getting Started

Welcome to my Markdown notes\!

Selected note: 1 of 3

Click different notes. The selected state drives the sidebar highlight, editor content, and status bar. Toggle the sidebar to see another state change.Notice that we don't manually tell the editor to change its text.

We update `selected`, and the UI derives the correct content.

That's the declarative/reactive mental model.

## 4.7 When should the UI re-render?

An important question:

If one small piece of state changes, should the entire application redraw?

Not necessarily.

Modern GUI frameworks try to avoid unnecessary work.

For example:

text

```text
Application
    |
    +---- Sidebar
    |
    +---- Editor
    |
    +---- Status Bar
```

Suppose only the sidebar visibility changes.

The framework may be able to update only the affected parts of the interface.

There are several stages worth distinguishing:

1. State mutation: Application data changes.
2. Notification/invalidation: Framework is informed that something may need updating.
3. Recomputation: Affected UI descriptions or layouts are recalculated.
4. Rendering: Changed visual content is painted.

These stages are conceptually distinct, even if a framework combines some of them.

Also, not every state change requires repainting. A data change that doesn't affect visible UI may not require any visual update.

# 4.8 How this relates to GPUI

Now let's connect these ideas to GPUI.

GPUI provides a state-management architecture centered around concepts such as:

- `Entity<T>` — a managed application entity.
- `Context<T>` — a context for interacting with an entity.
- `cx.notify()` — notifying the framework that an entity's observable state has changed.
- `cx.observe()` — observing changes to another entity.
- `Render` — defining how a view produces its UI.

A simplified conceptual example:

rust

```rust
struct Counter {
    count: usize,
}

impl Counter {
    fn increment(&mut self, cx: &mut Context<Self>) {
        self.count += 1;

        cx.notify();
    }
}
```

The important part is:

rust

```rust
cx.notify();
```

Changing a Rust field alone doesn't automatically tell GPUI that the UI should refresh.

The notification communicates that the entity has changed.

We'll explore the actual GPUI APIs in detail later.

For now, remember this distinction:

Rust manages memory and ownership. The GUI framework manages UI updates and their relationship to application state.

They work together, but solve different problems.

# 4.9 Knowledge check

State management quiz

0/5 answered

1. What is application state?

Only the widgets currently visible

Information describing the current condition of an application

The application's executable file

The operating system's event queue

2. What is the main idea behind declarative UI?

Manually update every widget

Describe the UI based on application state

Avoid using application state

Draw every pixel manually

3. When should a component generally use local state?

When its data is only relevant to that component

Whenever the application starts

Whenever data needs to be saved to disk

For every variable in the application

4. What does Rc provide?

Automatic UI rendering

Multiple shared owners of an allocation

Thread-safe mutation

Automatic persistence

5. What does cx.notify() conceptually do in GPUI?

Save the application to disk

Tell the framework that an entity's state changed

Create a new operating system process

Automatically update every Rust variable

 Submit answers


--- 
Next  Event Handling & Callbacks

Topics:

1. Event propagation.
2. Event bubbling and capturing.
3. Callbacks and closures in Rust.
4. Mouse and keyboard event handling.
5. Parent-child communication.
6. Actions versus callbacks.
7. How GPUI handles events.

One question to think about:

Suppose you click a note in the Sidebar.

- The Sidebar receives the click.
- It needs to tell the application that a different note was selected.
- The application updates its state.
- The Editor displays the new content.

How should these components communicate without becoming tightly coupled?

That's what we'll investigate in the next lesson.

---

-=-=-=-=-=-=

Excellent. We've reached another fundamental part of GUI architecture: Event Handling & Callbacks.

In the previous lesson, we learned how application state changes and how the UI reflects those changes.

Now we'll explore the mechanism that connects user interactions to state changes.

# Lesson 5. Event Handling & Callbacks

Our running example is still the Markdown note-taking application.

Imagine the user clicks a note in the sidebar.

What happens internally?

text

```text
User clicks a note
       |
       v
GUI framework receives mouse event
       |
       v
Event is dispatched to the relevant widget
       |
       v
Sidebar handles the event
       |
       v
Application state is updated
       |
       v
Editor displays the selected note
```

There are several concepts hidden in this seemingly simple interaction.

Let's break them down.

## 5.1 What is event handling?

An event represents something that happened.

Examples:

| Event | Description |
| --- | --- |
| MouseDown | Mouse button pressed |
| MouseUp | Mouse button released |
| MouseMove | Mouse moved |
| Click | Mouse click recognized |
| KeyDown | Keyboard key pressed |
| KeyUp | Keyboard key released |
| Scroll | User scrolls |
| Focus | Widget receives focus |
| Blur | Widget loses focus |

An event handler is a function that responds to an event.

For example:

rust

```rust
fn on_save_clicked() {
    println!("Saving document...");
}
```

Conceptually, a button registers this function as its event handler.

When the user clicks the button, the framework invokes it.

This is event-driven programming again, but now we're focusing on how individual components handle events.

## 5.2 What is a callback?

A callback is a function passed to another component or system so that it can be executed later.

Consider this example:

rust

```rust
fn save_document() {
    println!("Document saved");
}

fn create_button(callback: fn()) {
    // Store callback for later
}
```

We can pass a function as an argument:

rust

```rust
create_button(save_document);
```

The button doesn't need to know what `save_document()` actually does.

It only needs to know that it has a function it can invoke when clicked.

This creates a useful separation:

- Button: Detects interaction.
- Callback: Defines what should happen.
- Application: Decides what the action means.

### Why is this useful?

Imagine we have three buttons:

rust

```rust
create_button(save_document);
create_button(delete_document);
create_button(export_document);
```

The button implementation can remain the same.

Only the callback changes.

This is a fundamental mechanism for reusable UI components.

## 5.3 Closures in Rust

In real Rust GUI applications, callbacks often need access to additional data.

A normal function pointer isn't always sufficient.

This is where closures become useful.

A closure can capture variables from its surrounding environment.

rust

```rust
let filename = String::from("notes.md");

let callback = || {
    println!("Saving {filename}");
};

callback();
```

The closure captures `filename`.

You can also pass closures to functions:

rust

```rust
fn register_callback<F>(callback: F)
where
    F: Fn(),
{
    callback();
}

fn main() {
    let message = String::from("Hello GUI");

    register_callback(|| {
        println!("{message}");
    });
}
```

Here:

- `F` is a generic type.
- `Fn()` is a trait bound.
- The callback can capture its environment.

### Three important closure traits

| Trait | Behavior |
| --- | --- |
| `Fn` | Can be called repeatedly without mutating captured values |
| `FnMut` | Can mutate captured values |
| `FnOnce` | Can consume captured values; callable at least once |

For GUI programming, you'll frequently encounter `Fn` and `FnMut`.

Some frameworks also require callbacks to be `'static`, meaning they cannot contain non-`'static` borrowed references.

This is why ownership and closures are particularly important in Rust GUI development.

## 5.4 Event propagation

Now let's discuss a more interesting concept.

Remember our widget tree?

text

```text
Application Window
       |
       v
   Main Container
       |
       +------ Sidebar
       |          |
       |          +------ Note Item
       |
       +------ Editor
```

Suppose you click the Note Item.

Should only the Note Item receive the event?

What if the parent Sidebar also needs to know about it?

What if the Main Container needs to respond?

This is where event propagation comes in.

There are two commonly discussed propagation models.

### A. Bubbling

The event starts at the target element and moves upward through its ancestors.

text

```text
        Application Window
               ^
               |
         Main Container
               ^
               |
             Sidebar
               ^
               |
           Note Item
               |
          CLICK EVENT
```

Sequence:

1. Note Item receives the click.
2. Sidebar receives the event.
3. Main Container receives the event.
4. Application Window receives the event.

This is called event bubbling.

### B. Capturing

The event travels from the parent toward the target.

text

```text
        Application Window
               |
               v
         Main Container
               |
               v
             Sidebar
               |
               v
           Note Item
               |
          CLICK EVENT
```

Sequence:

1. Application Window receives the event first.
2. Main Container receives it.
3. Sidebar receives it.
4. Note Item receives it.

This is called event capturing.

Event propagation comparison

Bubbling

Child → ParentTarget handles event first, then ancestors.

Capturing

Parent → ChildAncestors handle event before target.

Not every GUI framework implements both phases.

Some use different event-routing strategies entirely.

The important thing is understanding that events can travel through a hierarchy rather than being handled only by the target widget.

## 5.5 Event consumption and propagation control

Suppose a user clicks a Delete button inside a note item.

The Delete button should handle that click.

But should the parent Note Item also interpret it as a request to select the note?

Maybe not.

Some event systems allow a handler to consume or stop propagation of an event.

Conceptually:

rust

```rust
fn on_delete_clicked(event: &mut Event) {
    delete_note();

    event.stop_propagation();
}
```

This is pseudocode, not a specific Rust framework API.

The general idea is:

- Handle the event.
- Prevent unwanted parent handlers from processing it.

This is especially useful when interactive widgets are nested inside other interactive widgets.

## 5.6 Parent-child communication

Now let's return to our main application.

The Sidebar needs to tell the application that a note was selected.

But we don't want the Sidebar to directly manipulate the Editor.

Why?

Because that would create tight coupling.

Consider this design:

rust

```rust
struct Sidebar {
    editor: Editor,
}

impl Sidebar {
    fn select_note(&mut self, index: usize) {
        self.editor.load_note(index);
    }
}
```

The Sidebar now knows about the Editor's internal implementation.

If we replace the Editor with a different component, we might need to change the Sidebar.

A better approach is to communicate through a callback.

### Callback-based design

rust

```rust
struct Sidebar {
    on_note_selected: Box<dyn Fn(usize)>,
}

impl Sidebar {
    fn select_note(&self, index: usize) {
        (self.on_note_selected)(index);
    }
}
```

The parent can provide the callback:

rust

```rust
let sidebar = Sidebar {
    on_note_selected: Box::new(|index| {
        println!("Selected note: {index}");
    }),
};
```

Now the Sidebar doesn't need to know what happens after a note is selected.

It simply reports the event.

The parent decides what to do.

Communication architecture

Sidebar

User selects note #2

Invokes callback

Parent Application

Updates selected\_note = 2

State change

Editor

Displays note #2

This is a common component communication pattern.

## 5.7 Actions versus callbacks

There's another concept worth introducing before GPUI.

A callback is generally a function invoked in response to an event.

An action represents an application-level intention.

Examples:

| Action | Meaning |
| --- | --- |
| `SaveDocument` | Save the current document |
| `DeleteNote` | Delete a note |
| `NewNote` | Create a new note |
| `ToggleSidebar` | Show or hide the sidebar |
| `Undo` | Undo the last operation |

Consider the keyboard shortcut Ctrl+S.

We could directly call the save callback.

But another approach is to dispatch a `SaveDocument` action.

rust

```rust
enum Action {
    SaveDocument,
    NewNote,
    DeleteNote,
}
```

Then:

rust

```rust
fn handle_action(action: Action) {
    match action {
        Action::SaveDocument => save_document(),
        Action::NewNote => create_note(),
        Action::DeleteNote => delete_note(),
    }
}
```

Why is this useful?

Because the same action can be triggered from multiple places:

text

```text
Toolbar Save Button ----+
                        |
Keyboard Shortcut ------+----> SaveDocument Action
                        |
Menu Item ---------------+
```

The actual save behavior is implemented once.

This is especially useful for applications with many keyboard shortcuts and menus.

GPUI has an explicit Actions and Key Bindings architecture, which we'll explore in detail later.

## 5.8 Practical Rust example

Let's combine what we've learned.

We'll build a simplified note-selection mechanism.

rust

```rust
struct Note {
    title: String,
}

struct App {
    notes: Vec<Note>,
    selected_note: Option<usize>,
}

impl App {
    fn select_note(&mut self, index: usize) {
        if index < self.notes.len() {
            self.selected_note = Some(index);

            println!(
                "Selected: {}",
                self.notes[index].title
            );
        }
    }
}
```

Now imagine our Sidebar receives a click.

It reports the selected index to the parent application.

The application updates its state.

The editor derives its content from the selected index.

Notice the separation:

- Sidebar detects the interaction.
- Application owns the selection logic and state.
- Editor displays the selected note.

This is a clean component architecture.

# 5.9 Interactive experiment: Event propagation

Let's simulate event bubbling.

Click the innermost widget and watch how the event reaches its parents.

Event propagation simulator

Choose a target, then dispatch a click event.

Application Window

Main Container

Sidebar

Note Item

Target: Not selected

 Dispatch click

[ ]Stop propagation after the target

 Reset experiment

# 5.10 How this relates to GPUI

Here are some GPUI concepts that correspond to what we learned.

| GUI concept | GPUI concept |
| --- | --- |
| Event handler | Event handling methods |
| Callback | Closures and handlers |
| Application action | `Action` |
| Keyboard shortcut | Key bindings |
| Entity state | `Entity<T>` |
| State notification | `cx.notify()` |
| Component communication | Context, entity observation, event mechanisms |

One particularly interesting GPUI concept is the distinction between actions and events.

- Actions represent commands or intentions.
- Events represent things that happened and can be delivered through the framework's event mechanisms.

We'll study their actual APIs when we start GPUI.

# 5.11 Knowledge check

Event handling quiz

0/5 answered

1. What is a callback?

A function passed to another component to be invoked later

A Rust memory allocator

A layout constraint

A widget tree

2. Which closure trait allows mutation of captured variables?

Fn

FnMut

FnOnce only

Copy

3. In event bubbling, where does the event start?

Application root

Parent container

Target element

Operating system shutdown

4. Why should Sidebar communicate through a callback rather than directly manipulating Editor?

To increase coupling

To avoid using Rust structs

To reduce tight coupling between components

To prevent state updates

5. Why are application actions useful?

They replace all application state

The same intention can be triggered from multiple input sources

They eliminate event loops

They automatically save every file

 Submit answers

--- 
Next: Keyboard Input & Focus Management

1. Keyboard events: KeyDown and KeyUp.
2. Focus and focus ownership.
3. Focus traversal between widgets.
4. Tab navigation.
5. Keyboard shortcuts and key combinations.
6. Text input versus application-level shortcuts.
7. How GPUI handles focus and key bindings.

One question to think about:

When you press Ctrl+S while typing inside a text editor, how does the application know whether that keystroke should insert text, trigger a shortcut, or be handled by another widget?

Understanding focus and keyboard event routing will help answer that.

---

-=-=-=-=-=-=-=-

Let's continue\! This lesson is particularly relevant to desktop GUI development because keyboard interaction is a major part of building a good desktop application.

Think about VS Code, Vim, Obsidian, or any text editor. You can perform many operations without touching the mouse.

To build our Markdown editor properly, we need to understand how GUI frameworks manage keyboard input and focus.

# Lesson 6. Keyboard Input & Focus Management

## 6.1 Understanding keyboard events

When a user presses a keyboard key, the operating system generates keyboard events.

The two fundamental events are:

- `KeyDown` — a key is pressed.
- `KeyUp` — a key is released.

For example, when pressing the letter A:

text

```text
User presses A
      |
      v
   KeyDown(A)
      |
      v
User holds A
      |
      v
   KeyUp(A)
```

Some operating systems and frameworks also generate repeated key-down events when a key is held.

A simplified Rust representation:

rust

```rust
enum KeyEvent {
    KeyDown(char),
    KeyUp(char),
}
```

A framework may use richer key representations, including modifiers, physical key codes, logical key values, and platform-specific information.

For example:

text

```text
KeyDown {
    key: "S",
    modifiers: ["CTRL"],
}
```

This is how an application can recognize keyboard shortcuts.

## 6.2 What is focus?

Imagine our Markdown application:

Markdown Notes

NOTE TITLE

Getting Started

EDITOR

Welcome to my Markdown editor.

Text cursor

Search: \[ \]

FocusedThe editor currently receives text input.

The editor has focus.

Focus determines which UI element is currently the primary recipient of keyboard input.

For example:

- If the editor has focus, typing `hello` inserts text into the document.
- If the search box has focus, typing `hello` updates the search query.
- If a button has focus, pressing Enter may activate it.

The important idea:

Keyboard events need a target, and focus helps determine that target.

## 6.3 Only one element usually has keyboard focus

In a conventional desktop window, there is generally one focused widget at a time.

Imagine these three components:

text

```text
Application
    |
    +---- Search Input
    |
    +---- Text Editor
    |
    +---- Save Button
```

Focus can move between them.

text

```text
Search Input  <-- Focus
Text Editor
Save Button
```

After clicking the editor:

text

```text
Search Input
Text Editor   <-- Focus
Save Button
```

After pressing Tab:

text

```text
Search Input
Text Editor
Save Button   <-- Focus
```

This is called focus management.

There are exceptions and more advanced concepts, such as nested focus scopes and multiple windows, but this single-focus mental model is a good starting point.

## 6.4 Focus traversal and Tab navigation

Most desktop applications support keyboard navigation.

The Tab key typically moves focus to the next focusable element.

Shift+Tab moves focus backward.

For example:

text

```text
Search Input
     |
    Tab
     v
Text Editor
     |
    Tab
     v
Save Button
     |
    Tab
     v
Settings Button
```

This sequence is often called the tab order or focus traversal order.

Why is this important?

- Accessibility.
- Keyboard-only navigation.
- Better productivity.
- Predictable user interaction.

A GUI framework needs to know which elements can receive focus and how focus should move between them.

Not every widget is focusable.

For example, a decorative separator normally doesn't need keyboard focus.

## 6.5 Focus versus selection

These concepts are related but different.

Focus means an element is the current keyboard interaction target.

Selection means some content or item is selected.

Consider a text editor:

text

```text
This is a Markdown document.
       ^^^^^^^^^
       Selected text
```

The editor has focus, and a portion of its text is selected.

Now consider a note sidebar:

text

```text
> Getting Started
  Rust Learning
  Project Ideas
```

The sidebar might have focus, and `Getting Started` might be the selected item.

An element can be focused without having a selection, and it can contain selected content.

# 6.6 Keyboard shortcuts

Keyboard shortcuts combine keys and modifiers to trigger application actions.

Common modifiers:

| Modifier | Example |
| --- | --- |
| Ctrl | Ctrl+S |
| Shift | Shift+Tab |
| Alt | Alt+F |
| Meta / Command | Cmd+S on macOS |

For our Markdown application:

| Shortcut | Action |
| --- | --- |
| Ctrl+N | New note |
| Ctrl+S | Save note |
| Ctrl+O | Open note |
| Ctrl+F | Search |
| Ctrl+B | Toggle bold |
| Ctrl+Z | Undo |

The important architectural distinction is between text input and application shortcuts.

### Example: Ctrl+S

When Ctrl+S is pressed, we generally want to save the document rather than insert an `s` character.

A simplified event handler:

rust

```rust
struct Modifiers {
    ctrl: bool,
    shift: bool,
    alt: bool,
}

struct KeyEvent {
    key: char,
    modifiers: Modifiers,
}

fn handle_key(event: KeyEvent) {
    if event.modifiers.ctrl && event.key == 's' {
        save_document();
    }
}
```

This is conceptual code; production frameworks generally have more sophisticated key representations.

## 6.7 The important question: Who handles the shortcut?

Let's consider a potentially confusing situation.

The user is typing inside the text editor and presses Ctrl+S.

Should the editor handle it?

Should the application window handle it?

Should the operating system handle it?

The answer depends on the shortcut's scope and the framework's event-routing rules.

A useful way to think about it:

- Text input: The focused editor receives normal typing input.
- Widget-level shortcuts: A focused component handles shortcuts relevant to itself.
- Window-level shortcuts: The window or application handles commands such as Save.
- System-level shortcuts: The operating system may reserve certain combinations.

A framework might have a key-binding system that resolves shortcuts according to focus context and binding precedence.

This is why focus and actions are closely related.

# 6.8 Focus scopes and nested components

Now imagine a settings dialog.

Application

Window

Settings Dialog

Theme

Dark

Font Size

14 px

Save button focused

 Save Settings

While the dialog is active, we may want Tab navigation to stay inside it.

This is where focus scopes become useful.

A focus scope defines a region in which focus navigation can be managed.

Common use cases:

- Modal dialogs.
- Dropdown menus.
- Command palettes.
- Popovers.
- Nested editors.

Some frameworks also support focus trapping, where keyboard focus cannot leave a modal dialog until it closes.

# 6.9 Interactive experiment: Focus and keyboard navigation

Let's simulate a simplified application with three focusable widgets.

Press Tab or Shift+Tab to move between them.

Focus simulator

Select a widget or use the navigation controls.

Search Input

Focused

Markdown Editor

Not focused

Write your Markdown here...

Save Button

Not focused

Ctrl+S

Shift+Tab  Tab

Event log

No key pressed yet

Current focus: Search Input

 Simulate Ctrl+S

 Reset

This is a simplified conceptual simulation. A real framework handles actual keyboard events, focus routing, and shortcut precedence.

# 6.10 How this relates to GPUI

GPUI provides explicit mechanisms for focus management and keyboard input.

Some important concepts you'll encounter:

| Concept | Purpose |
| --- | --- |
| `FocusHandle` | Represents a focusable target |
| `Focus` | Focus-related interaction |
| `Focusable` | Trait for focusable views |
| `on_key_down` | Handle keyboard key-down events |
| `KeyBinding` | Associate key combinations with actions |
| `actions!` | Declare application actions |
| `key_bindings` | Register keyboard shortcuts |

One particularly important GPUI distinction:

Focus management and action dispatch are related, but they aren't the same thing.

Focus determines where keyboard input is directed.

Key bindings determine which actions are associated with key combinations in the relevant context.

For example:

text

```text
Ctrl+S
  |
  v
Key Binding
  |
  v
SaveDocument Action
  |
  v
Application Handler
  |
  v
Save Current Note
```

We'll implement this properly when we start GPUI.

# 6.11 Knowledge check

Keyboard & focus quiz

0/5 answered

1. What does keyboard focus determine?

Which widget is the primary recipient of keyboard input

Which widget has the largest size

Which widget was created first

Which widget is rendered last

2. What typically happens when pressing Tab?

The application closes

Focus moves to the next focusable element

All widgets lose focus

The current document is saved

3. What is the difference between focus and selection?

They are exactly the same

Focus is keyboard targeting; selection identifies chosen content or items

Selection only applies to buttons

Focus only applies to text editors

4. What is a focus scope useful for?

Changing widget colors

Managing focus within a region such as a modal dialog

Saving application state

Creating a new event loop

5. What is the relationship between focus and key bindings?

Focus determines context for keyboard handling; key bindings associate key combinations with actions

They are unrelated

Focus automatically saves documents

Key bindings determine widget dimensions

 Submit answers

--- 

Next: Rendering & Painting

This is our final topic in GUI Fundamentals.

We'll explore:

1. What rendering actually means.
2. The difference between layout and rendering.
3. Retained-mode versus immediate-mode rendering.
4. The rendering pipeline.
5. Draw commands, shapes, text, and pixels.
6. GPU rendering versus CPU rendering.
7. How GPUI's Views and Elements participate in rendering.

One question to think about:

We have a widget tree, we know the size and position of every widget, and we know the current application state. How does all of that eventually become the pixels you see on your monitor?

That's what we'll investigate next.

---

-=-=-=-=-=-

Great\! We've reached the final topic in our GUI Fundamentals section.

So far, we've learned how a GUI application handles events, organizes widgets, calculates layouts, manages state, and processes keyboard input.

Now we need to understand how all of that becomes something visible on the screen.

# Lesson 7. Rendering & Painting

The central question:

How does a GUI framework turn a widget tree into pixels on a monitor?

Let's use our Markdown application again.

Markdown Notes

Notes

Getting Started

Rust Learning

Project Ideas

Getting Started

# Welcome

This is my first Markdown note.

Markdown Editor

What happens internally before you see this interface?

Let's find out.

## 7.1 What is rendering?

Rendering is the process of converting UI descriptions into visual output.

For example, we might describe a button as:

rust

```rust
struct Button {
    text: String,
    width: f32,
    height: f32,
    background_color: Color,
}
```

This describes what the button is.

But it doesn't actually draw anything.

The rendering system must turn this description into visual operations:

- Draw a background rectangle.
- Draw a border.
- Draw the text.
- Apply the appropriate colors.
- Position everything correctly.

Eventually, these operations produce pixels.

From description to pixels

Widget Description

Button { text: "Save", width: 100 }

Drawing Operations

Rectangle, border, text, colors

Rasterization

Convert shapes into pixel coverage

Pixels on screen

An important distinction:

Layout determines where things go. Rendering determines how they look.

## 7.2 Layout versus rendering

These two processes are related but solve different problems.

Imagine a button:

text

```text
+----------------------+
|        Save          |
+----------------------+
```

Layout calculates:

text

```text
x      = 100
y      = 200
width  = 120
height = 40
```

Rendering determines:

- Background color.
- Border thickness.
- Corner radius.
- Text color.
- Font.
- Text positioning.

Here's another way to visualize it:

Layout

Geometry and dimensions.

Rendering

Save

Visual appearance.

A framework often performs layout before painting, although real rendering systems may interleave or repeat these operations.

## 7.3 Understanding the rendering pipeline

Let's examine a simplified GUI rendering pipeline.

1. Application State
   The application contains the current data and state.
2. Widget / Element Tree
   The framework determines which UI elements should exist.
3. Layout Calculation
   Calculates positions, dimensions, and constraints.
4. Paint / Draw Operations
   Produces commands describing visual elements.
5. Rasterization
   Converts geometric descriptions into pixel coverage and colors.
6. Compositing and Presentation
   Combines visual layers and presents the resulting image.

Let's examine a few of these stages more closely.

### A. Layout calculation

The framework determines the geometry of each element.

For example:

text

```text
Window: 1200 x 800

Sidebar:
  x = 0
  y = 0
  width = 250
  height = 800

Editor:
  x = 250
  y = 0
  width = 950
  height = 800
```

### B. Paint operations

The framework now knows where everything belongs.

It can produce drawing instructions.

Conceptually:

rust

```rust
enum DrawCommand {
    Rectangle {
        x: f32,
        y: f32,
        width: f32,
        height: f32,
        color: Color,
    },

    Text {
        x: f32,
        y: f32,
        content: String,
    },
}
```

A button might produce:

rust

```rust
let commands = vec![
    DrawCommand::Rectangle {
        x: 100.0,
        y: 100.0,
        width: 120.0,
        height: 40.0,
        color: Color::Blue,
    },
    DrawCommand::Text {
        x: 140.0,
        y: 125.0,
        content: "Save".into(),
    },
];
```

This is a simplified illustration of a drawing-command representation.

### C. Rasterization

Computers ultimately display pixels.

But drawing instructions describe higher-level things like rectangles, circles, lines, and text.

Rasterization converts these shapes into pixel data.

For example:

A rectangle represented as pixels

A simplified pixel grid. Blue cells represent the filled region; the green outline shows its geometric boundary.

A GPU or CPU can perform rasterization depending on the rendering architecture.

Text rendering is more involved because fonts, glyph outlines, antialiasing, and shaping must also be handled.

## 7.4 Retained-mode versus Immediate-mode rendering

This is an important architectural distinction.

There are two broad approaches to describing and updating a UI.

### A. Retained-mode GUI

The framework maintains a representation of the UI.

For example:

text

```text
Application
    |
    +---- Window
             |
             +---- Sidebar
             |
             +---- Editor
             |
             +---- Toolbar
```

The framework retains this structure and manages its lifecycle.

When something changes, the framework determines what needs updating.

Examples of retained-mode GUI systems include traditional widget toolkits such as Qt Widgets and GTK.

### B. Immediate-mode GUI

The application describes the UI during each UI update or frame.

Conceptually:

rust

```rust
fn ui(ui: &mut Ui) {
    ui.label("Markdown Notes");

    if ui.button("Save").clicked() {
        save_document();
    }
}
```

The UI is described again as the framework processes its updates.

This doesn't necessarily mean every underlying GPU resource or piece of state is recreated every frame. Immediate-mode systems can retain internal resources and application state.

An example of an immediate-mode GUI library is Dear ImGui.

Comparison

Retained Mode

Persistent UI structureWindow

Sidebar

Editor

Framework maintains the UI representation.

Immediate Mode

Repeated UI descriptionDescribe Window

Describe Sidebar

Describe Editor

Application describes UI during updates.

### Where does GPUI fit?

GPUI uses a retained view/entity architecture together with a declarative element-building approach.

You describe views and their elements, while GPUI manages their lifecycle, layout, and rendering.

It's useful to understand both paradigms because GUI frameworks don't always fit neatly into only one category.

## 7.5 CPU rendering versus GPU rendering

Another important distinction is where the drawing work happens.

### CPU rendering

The CPU performs the drawing and rasterization work.

For example, software rendering can calculate which pixels should be colored and write them into a framebuffer.

Advantages:

- Doesn't require a dedicated GPU rendering pipeline.
- Can be relatively straightforward for simple drawing systems.

Disadvantages:

- Can become computationally expensive for complex interfaces.
- May consume substantial CPU resources.

### GPU rendering

The CPU prepares rendering commands and resources, while the GPU performs much of the graphics work.

A simplified flow:

text

```text
Application
    |
    v
CPU
    |
    | Prepare drawing commands
    v
Graphics API
    |
    v
GPU
    |
    | Rasterization / shading
    v
Framebuffer
    |
    v
Display
```

The GPU is particularly good at highly parallel graphics operations.

Modern desktop GUI frameworks often use GPU acceleration for some or most rendering work.

However, CPU and GPU responsibilities can be mixed. Text shaping, resource preparation, layout, and other operations may still happen on the CPU.

## 7.6 What is compositing?

Imagine our application has several visual layers:

text

```text
Layer 1: Application background
Layer 2: Sidebar
Layer 3: Editor
Layer 4: Dialog
Layer 5: Cursor and overlays
```

These layers need to be combined into a final image.

This process is called compositing.

For example, consider a modal dialog appearing above the application.

Markdown Notes

Editor content behind the dialog

Save changes?

Would you like to save before closing?

CancelSave

The dialog is composited above the application content.

Compositing is also important for:

- Transparency.
- Shadows.
- Animations.
- Overlays.
- Popovers.
- Window decorations.

## 7.7 When does rendering happen?

An important question:

Does the framework redraw the entire application every time something happens?

Not necessarily.

Modern rendering systems often use invalidation or dirty-region tracking.

For example:

Suppose the user changes the title of a note.

Only a few parts of the interface may need updating:

- Sidebar title.
- Editor title.
- Possibly the window title.

The framework may avoid recomputing or repainting unrelated content.

Two useful concepts:

Layout invalidation: Something changed that might affect element positions or sizes.

Paint invalidation: Something changed that affects visual appearance but might not affect geometry.

For example:

| Change | Possible consequence |
| --- | --- |
| Change text content | Layout and paint |
| Change background color | Paint |
| Change window size | Layout and paint |
| Change padding | Layout and paint |
| Change border color | Paint |

These are conceptual examples. Actual invalidation behavior depends on the framework and the affected element.

# 7.8 How this relates to GPUI

Now let's connect everything to GPUI.

GPUI separates application-level views from lower-level elements.

Some important concepts:

| GPUI concept | Responsibility |
| --- | --- |
| `Render` | Defines how a view produces UI |
| `div()` | Builds a composable element |
| `Element` | Represents a lower-level UI element |
| `Layout` | Determines element geometry |
| `Paint` | Performs painting operations |
| `Window` | Provides the window-level UI environment |

A simplified conceptual GPUI view:

rust

```rust
impl Render for MyView {
    fn render(
        &mut self,
        _window: &mut Window,
        _cx: &mut Context<Self>,
    ) -> impl IntoElement {
        div()
            .flex()
            .flex_col()
            .child("Markdown Notes")
            .child(
                div()
                    .flex()
                    .flex_row()
                    .child("Sidebar")
                    .child("Editor")
            )
    }
}
```

This is an illustrative GPUI-style example; exact signatures can vary by GPUI version.

Notice what we're doing:

- We define the view.
- We compose elements.
- We describe layout.
- GPUI manages the rendering process.

You generally don't manually calculate every pixel or write individual GPU commands for ordinary UI components.

GPUI handles much of this infrastructure.

# 7.9 Knowledge check

Let's test the concepts from this lesson.

Rendering fundamentals quiz

0/6 answered

1. What is the primary difference between layout and rendering?

Layout calculates geometry; rendering produces visual output

Layout handles events; rendering handles ownership

They are exactly the same

Rendering calculates application state

2. What is rasterization?

Converting drawing geometry into pixel coverage and colors

Changing application state

Managing keyboard focus

Creating widget trees

3. What characterizes retained-mode GUI systems?

The application describes the entire UI from scratch every frame

The framework maintains a representation of the UI

They cannot support GPU rendering

They cannot handle events

4. What is compositing?

Combining visual layers into a final image

Creating Rust closures

Calculating ownership

Dispatching keyboard events

5. What is paint invalidation?

A change that may require visual content to be repainted

A change to Rust ownership

A keyboard shortcut

A change to the event loop

6. Where does GPUI fit conceptually?

A pure immediate-mode UI library

A retained view/entity architecture with declarative element composition

A command-line framework

A CPU-only drawing library

 Submit answers

# 7.10 GUI Fundamentals — Completed\!

7 of 7 topics coveredLet's review what we've learned.

| # | Topic | Key takeaway |
| --- | --- | --- |
| 1 | Application Lifecycle | Event loops drive GUI applications |
| 2 | Widget Trees | Complex UIs are composed from smaller components |
| 3 | Layout Systems | Layout engines calculate geometry |
| 4 | State Management | UI reflects application state |
| 5 | Event Handling | Events and callbacks connect interactions to behavior |
| 6 | Keyboard & Focus | Focus determines keyboard input routing |
| 7 | Rendering | UI descriptions eventually become pixels |

## What I recommend before moving to GPUI

I suggest one intermediate step: build a small GUI application without GPUI.

Not the complete Markdown editor yet.

Instead, build a small application that combines the concepts we've learned:

Mini project: Notes Dashboard

Practice project

MEDevel.com | Open-source Apps for Healthcare and Enterprise

[medevel.com](https://medevel.com/notejet/)


--- 
Requirements

- Main window with sidebar and editor.
- Multiple notes.
- Select notes from sidebar.
- Edit selected note.
- Keyboard shortcut for saving.
- Show which component currently has focus.
- Basic save/load functionality.

What you'll practice

- Widget composition.
- Layout.
- Application state.
- Event handling.
- Focus management.
- Rendering through a GUI framework.

For this intermediate project, I'd suggest using egui.

Why?

- It's written in Rust.
- Its API is approachable.
- You can focus on GUI concepts instead of framework complexity.
- It provides a useful contrast with GPUI's architecture.

The contrast between immediate-mode egui and GPUI's retained view/entity architecture will be educational.

My suggested next step: Before writing the project, let's do a short architectural comparison of egui and GPUI. Then we'll decide how to structure the Notes Dashboard and implement it incrementally.

--- 


