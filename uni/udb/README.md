# udb

Unicon's built-in debugger

# Starting udb

Usage: udb \[options] \[file]

\[file]: Name of the program to load once udb starts

Options:

--line: Run udb without interactive command line.

-h, --help: Prints usage details

Used with the debug adapter protocol client-server contexts, will not accept file argument:

--adapter \<port>: Run udb in adapter mode as a server on port.

--adapterfactory \<port>: A service used for creating udb adapter instances.

--dapproxy \<port>: A service for facilitating communication between a target program and a client embedded terminal over port.

--connect \<port>: Run udb in adapter mode, connected to an editor that listens on port of this machine. See [below](#an-editor-that-listens).

--host \<address>: With --adapter, --adapterfactory or --dapproxy: the address udb listens on, and --dapproxy connects to. By default udb listens on all addresses of the machine (on macOS, on 127.0.0.1), so that an editor on another machine can connect; anyone who can reach the port can then debug and evaluate expressions. `--host 127.0.0.1` accepts connections from this machine only.

# Adapter mode

When run in adapter mode udb uses local TCP sockets for communication. Udb acts as the server for both the client IDE on \<port> and the program handling debuggee I/O on \<port>+10.

So running `udb --adapter 5000` means udb will expect a connection from the client on port 5000 followed by a connection on port 5010 for debuggee I/O. In this case running `udb --dapproxy 5010` will create the client for the second connection.

# Using adapter mode without an IDE

Launch udb in adapter mode with `udb --adapter <port>`

Have your client program connect to \<port>. [example client program](#example-client-program)

Udb now expects the client to begin sending [Debug Adapter Procotol](https://microsoft.github.io/debug-adapter-protocol/specification) messages. Specifically:
1. an initialize request
2. a launch request
3. setBreakpoints request (if needed)
4. a successful runInTerminal response
5. a configurationDone request

Receiving a launch request prompts udb to open a connection on port \<port>+10 as a server and redirect the debuggee's I/O through it.

Receiving a successful runInTerminal response indicates to udb that dapproxy has connected to port \<port>+10 and is ready to handle debuggee I/O.

Receiving a configurationDone request prompts udb to run the debuggee and begin debugging.

Once udb has received the launch request and opened the connection on \<port?>+10, you can run `udb --dapproxy <port>+10` to connect to the socket for debuggee I/O.

## The launch request

| Argument | |
| -------- | - |
| program  | The program, or the source file it was built from. It must have been built. |
| args     | The program's arguments: a list, or a string of words. |
| cwd      | The directory to run the program in. By default, udb's. |
| env      | Environment variables to add for the program. |

## An editor without a terminal

An editor that has no terminal to run `udb --dapproxy` in connects to \<port>+10 itself when it receives the runInTerminal request, and then sends the runInTerminal response, which needs no body. What the program writes arrives on that connection, and what the editor writes to it is the program's input.

## An editor that listens

With `udb --adapter`, anyone who can reach the port can connect in place of the editor. An editor that starts udb itself can listen on a port of its own instead, and start `udb --connect <port>`. The first line of udb's standard input is a word that the editor has made up for this session; it is not on the command line, which other users can see. udb connects to 127.0.0.1 on the port twice:

| When | The connection begins with the line | Then it carries |
| ---- | ----------------------------------- | --------------- |
| at the start | word `dap` | the Debug Adapter Protocol |
| at the launch request | word `run` | the output of the program, and its input |

The editor closes a connection that begins with anything else. There is no runInTerminal request; the launch request is answered when the second connection is made. The class `DapClient` of the library (package `dap`) is such an editor.

## What the adapter does while the program runs

The program runs inside udb. While it runs, udb looks for requests at clock ticks, about a hundred times in a second of the program's processor time:

| Request | |
| ------- | - |
| pause | Answered; the program stops with a stopped event of reason "pause". When an interrupt has stopped it, an output event names the signal. |
| setBreakpoints, setDataBreakpoints | Set and answered, and the program goes on. During a step they wait for its end. |
| disconnect | Answered, and udb ends. |
| stackTrace, scopes, variables, setVariable, evaluate, continue, next, stepIn, stepOut | Refused: "the program is running". |
| others | Answered if they need no program, or kept for the next stop. |

A program that waits, for input or in one long operation, has no clock ticks. An interrupt (SIGINT) sent to udb stops the program also in a long operation: udb reports a stopped event with the reason "pause", and then answers a pause request if one was sent after the interrupt. A program that waits for input stops when it gets some.

With the clock ticks the program runs in the interpreter that reports events, as it does when it has a breakpoint; without breakpoints, a program that only computes takes about half as long again.

udb ends when the editor closes the connection.

## Variables

Lists, tables, sets, records and objects have a variablesReference for their members. An element of a list or table is named by its subscript, as `[3]` or `["key"]`, a field of a record or object by its name, and a member of a set by its image. setVariable assigns to a variable, an element or a field; a member of a set, and a member of the result of an evaluate request, cannot be assigned. The elements of a table are in the order of their keys. The arguments start and count of a variables request ask for a part of the members of a structure. In an expression that is evaluated in a method, the fields of its object are variables, as they are in the source of the method. A hover request for a name that is no variable of the frame is refused.

## Breakpoints

A breakpoint can have a condition, an expression in the scope of the breakpoint's line: the program stops there when the expression succeeds. udb evaluates it by compiling it, which takes some milliseconds at each arrival. A breakpoint can also have a hit condition: a number, which may follow one of `< <= = == > >= %`. The program stops when the count of its arrivals at the breakpoint compares so with the number, or with `%` is a multiple of it; without an operator, from that arrival on. Arrivals where the condition fails are not counted. A hit condition that is not understood is reported in the message of the breakpoint, which then stops at every arrival. A breakpoint on a line that has no code is set at the next line of the file that has some, and the response gives that line; if there is none, the breakpoint is not verified, and its message says so. The program stops at a breakpoint when it arrives where the code of the line starts: not when a procedure returns to the line, nor when a generator on the line is resumed, as it is each time around `every x := !L do` with a body on other lines.

**Note about requests**:<br />
Based on the [DAP documentation](https://microsoft.github.io/debug-adapter-protocol/overview) the launch request should be sent after the configurationDone request, but VSCode sends the launch request immediately after it receives an initialize response from udb. Udb does what setup it can after the actual launch request, but doesn't actually launch the debuggee until configuration is done. So the configurationDone request is what actually triggers launching the debuggee, since it is the last request sent by VSCode before debugging should start.

## Example client program

```
import json

procedure main(argv)
	port := (if &features == "MacOS" then "127.0.0.1" else "") || ":" || argv[1]
	prog := argv[2]
	sock := open(port, "n")
	
	init := [
		"seq": 1
		"type": "request"
		"command": "initialize"
		"arguments": [
			"adapterID": "udap"
		]
	]
	
	launch := [
		"command":"launch"
		"arguments":[
			"type":"unicon-debugger"
			"request":"launch"
			"name":"Launch in Unicon"
			"program":prog
		]
		"type":"request"
		"seq":2
	]
	
	run := [
		"type": "response"
		"seq":3
		"command":"runInTerminal"
		"request_seq":3
		"success": "__true__"
		"body": [
			"shellProcessId":1000
		]
	]
	
	config := [
	   "command":"configurationDone"
		"type":"request"
		"seq":4
	]
	
	msg := tojson(init)
	msg := "Content-Length: "||*msg||"\r\n\r\n"||msg
	writes(sock, msg)
	
	msg := tojson(launch)
	msg := "Content-Length: "||*msg||"\r\n\r\n"||msg
	writes(sock, msg)
	
	msg := tojson(run)
	msg := "Content-Length: "||*msg||"\r\n\r\n"||msg
	writes(sock, msg)
	
	msg := tojson(config)
	msg := "Content-Length: "||*msg||"\r\n\r\n"||msg
	writes(sock, msg)
	
	repeat every s := !select([sock, &input]) do
      writes(ready(s === sock)) | writes(sock, ready())
		
end
```

# Running udb in VSCode's extension development environment

Make sure you have an updated version of Node installed.

Clone the extension's repository and install dependencies:

```
git clone https://github.com/mstreeter10/vscode-unicon-debug.git
```
```
cd vscode-unicon-debug
```
```
npm i
```

Open the repo in VSCode.

Under "Run and Debug" select "Run Extension".

Within the development environment:
- open a unicon file
- Under Run and Debug select Run and Debug or create a launch.json file and select Launch in Unicon

# Basic Commands

`help` provides full usage details for all commands (except eval)

| Command       |                                                      |
| ------------- | ---------------------------------------------------- |
| udb [program] | Starts UDB and loads the executable program into it. |
| load program  | Loads a new program into udb.                        |
| run [arglist] | Executes the already loaded program [with arglist].  |
| break line    | Sets a breakpoint in the source code (line).         |
| break proc    | Sets a breakpoint at the entry of procedure (proc).  |
| where         | Backtraces and displays the current program stack.   |
| print expr    | Displays the value of (expr).                        |
| continue      | Resumes the program execution.                       |
| next          | Executes the next line and steps over any procedure. |
| step          | Executes the next line and steps into any procedure  |
| pstep         | Executes next pattern element that moves the cursor. |
| quit          | Quits the current UDB session.                       |
| help          | Shows more info about different commands.            |

## Breakpoints

- The program stops at a breakpoint when it arrives where the code of the line starts. It does not stop when a procedure that the line has called returns to it, nor when a generator on the line is resumed: a breakpoint on the line of `every x := gen() do` with a body on other lines stops once for the loop, and one on a loop that is written on a single line stops once, when the loop is entered. A `while` line whose body is on other lines stops each time around.
- A breakpoint on a line without code, such as a comment or a declaration, is set at the next line of the file that has code, which can be in the next procedure. The message says at which line it is. If no such line follows, no breakpoint is set.

## Names of a frame

`print -l`, `print -p` and `print -s` list the locals, the parameters and the statics of the selected frame (`frame`, `up`, `down`), in the order of their names.

## `eval <expr>`
Evaluates expression expr as Unicon code in the context of the current execution state (with side effects) and displays the result.

`eval` has access to all variables and functions within the current scope of the target program.

Expression failure is indicated by `"failure"` and runtime errors generated by expr will be displayed.