-module(step).
-export([start/0, start/1]).
-export([step_start/1]).
-export([step/4]).
-export([continue/0, stop/0, set_mode/1, set_break/2]).
-export([load_file/2]).

%% -export([init/1]).

-include_lib("kernel/include/file.hrl").

-define(STEP_SERVER, step_server).
%% front end modules
-define(FRONT, step_stdio).  %% step_epxw|step_tty
-type front() :: step_stdio | step_epxw | step_tty | atom().
-type mode() :: step | next | running.
-type file_data() ::
	#{ info => file:file_info(),
	   filename => file:filename(),
	   lines => {Row::unicode:chardata()},
	   line_length => non_neg_integer(),
	   num_lines => non_neg_integer() }.
	   
-define(TAB, $\s,$\s).

-type binding() :: maybe_improper_list(Var::atom(),Val::term()).
-type frame() :: #{ filename => string(),
		    module => atom(), function => atom(),
		    arity => non_neg_integer(), 
		    line => non_neg_integer(),
		    bindings => [binding()] }.
-type proc_info() :: #{ stack => [frame()] }.

-record(s,
	{ 
	  mode = step :: mode(),
	  front = step_stdio :: front(),
	  files = #{}   :: #{ Filename::string() => file_data() },
	  proc  = #{}   :: #{ pid() => proc_info() },
	  next  = #{}   :: #{ pid() => {Module::atom(),Line::non_neg_integer()}},
	  break = #{}   :: #{ {Module::atom(),Line::non_neg_integer()} => 
				  boolean() }
	}).

start() ->
    step_start([?FRONT]).
start(Args) when is_list(Args) ->
    step_start([?FRONT|Args]).
    
step_start([Front,Mod,Fun|As]) ->
    init(Front),
    Args = parse_args(As),
    apply(Mod, Fun, Args).

parse_args([A|As]) ->
    String = atom_to_list(A),
    try list_to_integer(String) of
	Int ->
	    [Int|parse_args(As)]
    catch
	error:_ ->
	    try list_to_float(String) of
		Flt -> 
		    [Flt|parse_args(As)]
	    catch
		error:_ ->
		    [String|parse_args(As)]
	    end
    end;
parse_args([]) ->
    [].

init(Front) ->
    case whereis(?STEP_SERVER) of
        undefined ->
            Pid = spawn(fun() -> init_(Front) end),
            register(?STEP_SERVER, Pid),
            ok;
        _ ->
            already_running
    end.

stop() ->
    case whereis(?STEP_SERVER) of
        undefined -> ok;
        Pid -> 
            Pid ! stop,
            ok
    end.

continue() ->
    case whereis(?STEP_SERVER) of
        undefined -> {error, not_running};
        Pid ->
            Pid ! continue,
            ok
    end.

set_break(Module, Line) ->
    case whereis(?STEP_SERVER) of
        undefined -> {error, not_running};
        Pid ->
            Pid ! {break, Module, Line},
            ok
    end.    

set_mode(Mode) when Mode =:= step; Mode =:= next; Mode =:= running ->
    case whereis(?STEP_SERVER) of
        undefined -> {error, not_running};
        Pid ->
            Pid ! {set_mode, Mode},
            ok
    end.

step(Tag,Line,Info,Bindings) ->
    case whereis(?STEP_SERVER) of
        undefined ->
	    case Tag of 
		{leave,Value} -> Value;
		_ -> ok
	    end;
        Pid ->
            Pid ! {step,self(),Tag,Line,Info,Bindings},
            receive
                continue ->
		    case Tag of 
			{leave,Value} -> Value;
			_ -> ok
		    end
            end
    end.

init_(Front) ->
    (catch error_logger:tty(false)),
    Handle = Front:start(),
    Result = server_loop(Handle, #s { front = Front }),
    Front:stop(Handle),
    Result.

server_loop(Handle, S) ->
    receive
        {step,From,Tag={enter,FA},Line,Info,Bnds} ->
	    %% enter a function
	    S0 = do_enter(S, From, FA, Line, Info, Bnds),
	    case (S0#s.mode =:= step) orelse
		((S0#s.mode =:= next) andalso is_next(S0,From,Line)) orelse
		((S0#s.mode =:= running) andalso is_break(S0,From,Line)) of
		true ->
		    Bindings = to_eval_bindings(Bnds),
		    Filename = maps:get(filename, Info),
		    case load_file(Filename, S0) of
			{new,S1} ->
			    FileData = maps:get(Filename, S1#s.files),
			    (S#s.front):set_file(Handle, From, FileData),
			    (S#s.front):set_line(Handle, From, Tag, Info, Line),
			    S2 = command_loop(Handle, From, S1, Bindings),
			    server_loop(Handle, S2);
			{old,S1} ->
			    (S#s.front):set_line(Handle, From, Tag, Info, Line),
			    S2 = command_loop(Handle, From, S1, Bindings),
			    server_loop(Handle, S2);
			{error,_Err} ->
			    From ! continue,
			    server_loop(Handle, S)
		    end;
		false ->
		    %% move on
		    From ! continue,
		    server_loop(Handle, S0)
	    end;

	{step,From,Tag={leave,_Value},Line,Info,Bnds} ->
	    case (S#s.mode =:= step) orelse
		((S#s.mode =:= next) andalso is_next(S,From,Line)) orelse
		((S#s.mode =:= running) andalso is_break(S,From,Line)) of
		true ->
		    (S#s.front):set_line(Handle, From, Tag, Info, Line),
		    S1 = do_leave(S, From),
		    Bindings = to_eval_bindings(Bnds),
		    S2 = command_loop(Handle, From, S1, Bindings),
		    server_loop(Handle, S2);
		false ->
		    %% move on
		    S1 = do_leave(S, From),
		    From ! continue,
		    server_loop(Handle, S1)
	    end;

	{step,From,Tag=leave,Line,Info,Bnds} ->
	    case (S#s.mode =:= step) orelse
		((S#s.mode =:= next) andalso is_next(S,From,Line)) orelse
		((S#s.mode =:= running) andalso is_break(S,From,Line)) of
		true ->
		    (S#s.front):set_line(Handle, From, Tag, Info, Line),
		    S1 = do_leave(S, From),
		    Bindings = to_eval_bindings(Bnds),
		    S2 = command_loop(Handle, From, S1, Bindings),
		    server_loop(Handle, S2);
		false -> %% move on
		    S1 = do_leave(S, From),
		    From ! continue,
		    server_loop(Handle, S1)
	    end;

	{step,From,Tag=step,Line,Info,Bnds} ->
	    case (S#s.mode =:= step) orelse
		((S#s.mode =:= next) andalso is_next(S,From,Line)) orelse
		((S#s.mode =:= running) andalso is_break(S,From,Line)) of
		true ->
		    S1 = do_step(S, From, Line, Bnds),
		    (S1#s.front):set_line(Handle, From, Tag, Info, Line),
		    Bindings = to_eval_bindings(Bnds),
		    S2 = command_loop(Handle, From, S1, Bindings),
		    server_loop(Handle, S2);
		false ->
		    S1 = do_step(S, From, Line, Bnds),
		    From ! continue,
		    server_loop(Handle, S1)
	    end;

        {set_mode, NewMode} ->
            server_loop(Handle, S#s { mode = NewMode });

	{break, Module, Line} ->
	    Break = (S#s.break)#{ {Module,Line} => true },
	    S1 = S#s { break = Break },
	    server_loop(Handle, S1);

        continue ->
            server_loop(Handle, S#s { mode = running });
        stop ->
            ok;
	Other ->
	    erlang:display({server_loop, other, Other}),
	    error
    end.

do_enter(S, From, FA, Line, Info, Bnds) ->
    Proc = S#s.proc,
    ProcInfo = maps:get(From, Proc, #{}),
    Stack = maps:get(stack, ProcInfo, []),
    Stack1 = push_frame(Stack, FA, Line, Info, Bnds),
    ProcInfo1 = ProcInfo#{ stack => Stack1 },
    S#s { proc = Proc#{ From => ProcInfo1 }}.

do_leave(S, From) ->
    Proc = S#s.proc,
    ProcInfo = maps:get(From, Proc, #{}),
    Stack = maps:get(stack, ProcInfo, []),    
    Stack1 = pop_frame(Stack),
    ProcInfo1 = ProcInfo#{ stack => Stack1 },
    S#s { proc = Proc#{ From => ProcInfo1 }}.

%% do_step: update current line and bindings
do_step(S, From, Line, Bnds) ->
    Proc = S#s.proc,
    ProcInfo = maps:get(From, Proc, #{}),
    Stack1 = case maps:get(stack, ProcInfo, []) of
		 [Entry|Stack0] ->
		     [Entry#{ line => Line, bindings => Bnds}|Stack0];
		 [] ->
		     []
	     end,
    ProcInfo1 = ProcInfo#{ stack => Stack1 },
    S#s { proc = Proc#{ From => ProcInfo1}}.


push_frame(Stack, {Func,Arity}, Line, Info, Bnds) ->
    #{ module := Module, filename := Filename } = Info,
    [#{ module => Module, 
	filename => Filename,
	function => Func,
	arity => Arity,
	line => Line,
	bindings => Bnds } | Stack].

pop_frame([]) -> [];
pop_frame([_|Stack]) -> Stack.

%% extract next line info / undefined
next_line(S, Proc) ->
    ProcInfo = maps:get(Proc, S#s.proc, #{}),
    [Frame|Fs] = maps:get(stack, ProcInfo, [#{}]),
    Depth = length(Fs)+1,
    Module = maps:get(module, Frame, undefined),
    Line = maps:get(line, Frame, -1),
    {Module, Depth, Line+1}.

is_next(S, Proc, Line) ->
    ProcInfo = maps:get(Proc, S#s.proc, #{}),
    [Frame|Fs] = maps:get(stack, ProcInfo, [#{}]),
    Depth = length(Fs)+1,
    Module = maps:get(module, Frame, undefined),
    Next = maps:get(Proc, S#s.next, {undefined,0,0}),
    case Next of
	{Module, Depth, Line0} when Line >= Line0 ->
	    true;
	_ ->
	    false
    end.

is_break(S, Proc, Line) ->
    ProcInfo = maps:get(Proc, S#s.proc, #{}),
    [Frame|_] = maps:get(stack, ProcInfo, [#{}]),
    Module = maps:get(module, Frame, undefined),
    maps:get({Module,Line}, S#s.break, false).

to_eval_bindings(Bindings) ->
    to_eval_bindings_(Bindings, erl_eval:new_bindings()).

to_eval_bindings_([[Var|Val]|Bindings], Bs) ->
    to_eval_bindings_(Bindings, erl_eval:add_binding(Var,Val,Bs));
to_eval_bindings_([], Bs) ->
    Bs.

command_loop(Handle, From, S, Bindings) ->
    case (S#s.front):input(Handle) of
	eof ->
	    From ! continue,
	    S;
	Line ->
	    Line1 = string:trim(Line),
	    out(S, Handle, "\r\n"),
	    command_line_(Line1, Handle, From, S, Bindings)
    end.

command_line_(<<"">>, _Handle, From, S, _Bindings) ->
    From ! continue,  %% or loop?
    S;
command_line_(<<"s">>, _Handle, From, S, _Bindings) ->
    From ! continue,
    S#s { mode = step };
command_line_(<<"n">>, _Handle, From, S, _Bindings) ->
    From ! continue,
    Next = (S#s.next)#{ From => next_line(S, From) },
    S#s { mode = next, next = Next };
command_line_(<<"r">>, _Handle, From, S, _Bindings) ->
    From ! continue,
    S#s { mode = running };
command_line_(<<"?">>, Handle, From, S, Bindings) -> %% next?
    ProcInfo = maps:get(From, S#s.proc, #{}),
    Stack = maps:get(stack, ProcInfo, []),
    print_stack_frames(S, Handle, 1, lists:reverse(Stack)),
    print_variables(S, Handle, Bindings),
    command_loop(Handle, From, S, Bindings);
command_line_(Line, Handle, From, S, Bindings) -> %% next?
    case erl_scan:string(binary_to_list(Line)) of
	{ok, Ts0, _Eol} ->
	    Ts = case lists:keymember(dot, 1,Ts0) of
		     true -> Ts0;
		     false -> Ts0++[{dot,1}]
		 end,
	    case erl_parse:parse_exprs(Ts) of
		{ok,Exprs} ->
		    try erl_eval:exprs(Exprs,Bindings) of
			{value,Value,Bindings1} ->
			    outf(S, Handle, "~p\r\n", [Value]),
			    command_loop(Handle, From, S, Bindings1)
		    catch
			error:Reason ->
			    errf(S,Handle,"~p",[Reason]),
			    command_loop(Handle, From, S, Bindings)
		    end;
		{error, {_Ln2,Mod2,Error2}}->
		    err(S, Handle, Mod2:format_error(Error2)),
		    command_loop(Handle, From, S, Bindings)
	    end;
	{error,{_Ln3,Mod3,Error3}} ->
	    err(S, Handle, Mod3:format_error(Error3)),
	    command_loop(Handle, From, S, Bindings)
    end.

print_variables(_S,_Handle, []) ->
    ok;
print_variables(S,Handle,[{Var,Value}|Vs]) ->
    outf(S, Handle, "    ~s = ~p~n", [Var, Value]),
    print_variables(S,Handle,Vs).

print_stack_frames(S,Handle,Depth,[Frame|Frames]) ->
    #{ filename := Filename, 
       module := Module, function := Function, arity := Arity, 
       line := Line } = Frame,
    outf(S, Handle, "~w ~s:~w: ~s:~s/~w\n",
	 [Depth, Filename, Line, Module, Function, Arity]),
    print_stack_frames(S, Handle, Depth+1, Frames);
print_stack_frames(_S,_Handle, _Depth, []) ->
    ok.


load_file(Filename, S) ->
    case maps:get(Filename, S#s.files, undefined) of
	undefined ->
	    case file:read_file_info(Filename) of
		{ok, Info} ->
		    FileData = read_file(Filename, Info),
		    Files = maps:put(Filename, FileData, S#s.files),
		    {new, S#s{ files = Files }};
		{error, Error} ->
		    {error, Error}
	    end;
	FileData ->
	    %% fixme: only check this sometimes?
	    Info0 = maps:get(info, FileData),
	    case file:read_file_info(Filename) of
		{ok, Info1} when Info0#file_info.mtime =:= 
				 Info1#file_info.mtime ->
		    %% nothing changed
		    {old, S};
		{ok, Info1} ->
		    FileData = read_file(Filename, Info1),
		    Files = maps:put(Filename, FileData, S#s.files),
		    {new, S#s{ files = Files }};
		{error, Error} ->
		    {error, Error}
	    end
    end.
		    
read_file(Filename, Info) ->
    {ok, Bin} = file:read_file(Filename),
    {N, M, Lines} = split_lines(Bin),
    #{ info => Info, filename => Filename, lines => Lines,
       line_length => M, num_lines => N }.

split_lines(Bin) ->
    Lines = binary:split(Bin, [<<"\r\n">>, <<"\n">>, <<"\r">>], [global,trim]),
    unpack_lines(Lines, 0, 0, []).

unpack_lines([Line|Lines], W, H, Acc) ->
    Cs = inject_tab(unicode:characters_to_list(Line, utf8)),
    unpack_lines(Lines, max(W, length(Cs)), H+1, [Cs|Acc]);
unpack_lines([], W, H, Acc) ->
    {H, W, list_to_tuple(lists:reverse(Acc))}.

inject_tab([$\t|Cs]) ->
    [?TAB | inject_tab(Cs)];
inject_tab([C|Cs]) ->
    [C | inject_tab(Cs)];
inject_tab([]) ->
    [].

out(S, Handle, Data) ->
    (S#s.front):output(Handle, Data).
outf(S, Handle, Fmt, Args) ->
    (S#s.front):output(Handle, io_lib:format(Fmt, Args)).

err(S, Handle, Data) ->
    (S#s.front):error(Handle, Data).
errf(S, Handle, Fmt, Args) ->
    (S#s.front):error(Handle, io_lib:format(Fmt, Args)).
