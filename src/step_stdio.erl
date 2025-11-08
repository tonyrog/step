%%% @author Tony Rogvall <tony@rogvall.se>
%%% @copyright (C) 2025, Tony Rogvall
%%% @doc
%%%    step debugger stdio front end
%%% @end
%%% Created :  4 Nov 2025 by Tony Rogvall <tony@rogvall.se>

-module(step_stdio).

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

stop(Stdio) ->
    Stdio ! {self(), stop, []}.
    
set_file(Stdio,Proc,FileData) ->
    Stdio ! {self(), set_file, [Proc,FileData]}.

set_line(Stdio,Proc,Tag,Info,Line) ->
    Stdio ! {self(), set_line, [Proc,Tag,Info,Line]}.

input(Stdio) ->
    Stdio ! {self(), input, []},
    receive
	{Stdio, line, [Line]} ->
	    Line
    end.

output(Stdio, Data) ->
    Stdio ! {self(), output, [Data]}.

error(Stdio, Data) ->
    Stdio ! {self(), error, [Data]}.
    
init(Parent, GroupLeader) when is_pid(Parent), is_pid(GroupLeader) ->
    %% erlang:group_leader(GroupLeader, self()),
    IoDevice = standard_io,
    loop(Parent, IoDevice, #{ line => 0,
			      window_lines => 3
			    }).

loop(Step, IoDevice, User) ->
    receive
	{Step, stop, []} ->
	    ok;
	{Step, set_file, [_Proc, FileData]} ->
	    loop(Step, IoDevice, User#{ data => FileData, line => 1 });
	{Step, set_line, [_Proc, _Tag, _Info, Line]} ->
	    show_lines(IoDevice, User, Line),
	    loop(Step, IoDevice, User#{ line => Line  });
	{Step, input, []} ->
	    Line = io:get_line(IoDevice, ">> "),
	    Step ! {self(), line, [list_to_binary(Line)]},
	    loop(Step, IoDevice, User);

	{Step, output, Chars} ->
	    io:put_chars(IoDevice, [">> ", Chars]),
	    loop(Step, IoDevice, User);	    

	{Step, error, Chars} ->
	    io:put_chars(IoDevice, [">> ", Chars]),
	    loop(Step, IoDevice, User)
    end.

show_lines(IoDevice, User, Line) ->
    FileData = maps:get(data, User),
    Lines = maps:get(lines, FileData),
    L1 = max(1, Line-2),
    L2 = min(tuple_size(Lines), Line+2),
    lists:foreach(
      fun(L) ->
	      C = if L =:= Line -> "> "; true -> "  " end,
	      io:format(IoDevice, "~s~s\n", [C, element(L, Lines)])
      end, lists:seq(L1, L2)).
