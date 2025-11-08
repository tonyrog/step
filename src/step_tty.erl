%%% @author Tony Rogvall <tony@rogvall.se>
%%% @copyright (C) 2025, Tony Rogvall
%%% @doc
%%%    step debugger tty front end
%%% @end
%%% Created :  4 Nov 2025 by Tony Rogvall <tony@rogvall.se>

-module(step_tty).

-export([start/0]).
-export([stop/1]).
-export([set_file/3]).
-export([set_line/5]).
-export([input/1]).
-export([output/2]).
-export([error/2]).

start() ->
    Parent = self(),
    GroupLeader = group_leader(),
    spawn_link(fun() -> init(Parent, GroupLeader) end).

stop(TTY) ->
    TTY ! {self(), stop, []}.
    
set_file(TTY,Proc,FileData) ->
    TTY ! {self(), set_file, [Proc,FileData]}.

set_line(Pid,Proc,Tag,Info,Line) ->
    Pid ! {self(), set_line, [Proc,Tag,Info,Line]}.

input(Pid) ->
    Pid ! {self(), input, []},
    receive
	{Pid, line, [Line]} ->
	    Line
    end.

output(Pid, Data) ->
    Pid ! {self(), output, [Data]}.

error(Pid, Data) ->
    Pid ! {self(), error, [Data]}.
    
    
init(Parent, GroupLeader) when is_pid(Parent), is_pid(GroupLeader) ->
    erlang:group_leader(GroupLeader, self()),
    tty:load(),
    %% TTY = tty:open(),
    TTY = user,
    Res = tty:get_tty_geometry(TTY),
    {W,H} = Res,
    tty:set_unicode_state(TTY, true),
    tty:csi(TTY, {fg, white}),
    loop(Parent, TTY, #{ width => W, height => H,
			 line => 0, top_line => 0,
			 window_lines => W}).

loop(Step, TTY, User) ->
    receive
	{Step, stop, []} ->
	    tty:close(TTY);

	{Step, set_file, [_Proc, FileData]} ->
	    loop(Step, TTY, User#{ data => FileData,
				   line => 1, top_line => 1 });

	{Step, set_line, [Proc, _Tag, Info, Line]} ->
	    step_info(TTY, Proc, Info),
	    TopLine = top_line(Line, User),
	    show_lines(TTY, User, Line),
	    loop(Step, TTY, User#{ line => Line, top_line => TopLine });
	
	{Step, input, []} ->
	    tty:outputf(TTY, ">> ", []),
	    Line = tty:get_line(TTY, ?MODULE),
	    Step ! {self(), line, [Line]},
	    loop(Step, TTY, User);

	{Step, output, Chars} ->
	    infof(TTY, ">> ", Chars),
	    loop(Step, TTY, User);	    

	{Step, error, Chars} ->
	    errorf(TTY, ">> ", Chars),
	    loop(Step, TTY, User)
    end.

top_line(Line, User) ->
    NumLines = maps:get(window_lines, User, 0),
    MidLine  = NumLines div 2,
    max(1, Line - MidLine).

step_info(TTY, Proc, Info) when is_pid(Proc) ->
    Filename = maps:get(filename, Info, "*undefined*"),
    Module = maps:get(module, Info, undefined),
    Function = maps:get(function, Info, undefined),
    Arity = maps:get(arity, Info, 0),
    Line = maps:get(line, Info, 0),
    infof(TTY, "=== ~s:~w: [~s:~s/~w] (pid ~p) ===\n", 
	  [Filename, Line, Module, Function, Arity, Proc]).    

show_lines(TTY, User, Line) ->
    FileData = maps:get(data, User),
    Lines = maps:get(lines, FileData),
    L1 = max(1, Line-1),
    L2 = min(tuple_size(Lines), Line+1),
    goto(L1, 1),
    lists:foreach(
      fun(L) ->
	      C = if L =:= Line -> "> "; true -> "  " end,
	      infof(TTY, "~s~s\n", [C, element(L, Lines)])
      end, lists:seq(L1, L2)).

errorf(TTY, Fmt, Args) ->
    tty:csi(TTY, {fg, light_red}),
    tty:outputf(TTY, Fmt, Args),
    tty:csi(TTY, {fg, white}).

infof(TTY, Fmt, Args) ->
    tty:csi(TTY, {fg, light_yellow}),
    tty:outputf(TTY, Fmt, Args),
    tty:csi(TTY, {fg, white}).

goto(Row, Col) ->
    {ok, Chars} = prim_tty:tgoto("\e[%d;%dH", Row, Col),
    io:put_chars(user, Chars).
