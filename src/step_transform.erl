-module(step_transform).
-export([parse_transform/2]).

parse_transform(Forms, Options) ->
    transform_forms(Forms, Options).

transform_forms([Form={attribute,_Ln,file,{FileName,_}}|Forms], Options) ->
    [Form | transform_forms(Forms,[{filename,FileName}|Options])];
transform_forms([Form={attribute,_Ln,module, Module}|Forms], Options) ->
    [Form | transform_forms(Forms,[{module,Module}|Options])];
transform_forms([Form|Forms], Options) ->
    [transform_form(Form, Options) |
     transform_forms(Forms, Options)];
transform_forms([], Options) ->
    [make_step_function(Options)].

transform_form({function, Line, Name, Arity, Clauses},_Options) ->
    {NewClauses, _Counter1, _Vars1} = transform_clauses(Clauses, Name, 0, 1),
    {function, Line, Name, Arity, NewClauses};
transform_form(Form, _Options) ->
    Form.

transform_clauses([C|Cs], FunName, CurrentBnd, Counter) ->
    {C1, Counter1, _Vars1} = transform_clause(C, FunName, CurrentBnd, Counter),
    {Cs1, Counter2, Vars2} = transform_clauses(Cs, FunName, CurrentBnd, Counter1),
    {[C1|Cs1], Counter2, Vars2};
transform_clauses([], _FuncName, _CurrentBnd, Counter) ->
    {[], Counter, []}.

transform_clause({clause, Line, Patterns, Guards, Body}, FunName,
		 CurrentBnd, Counter) ->
    Arity = length(Patterns),
    PatternVars = extract_vars(Patterns),
    {Bind,TagData,Cnt} =
	if CurrentBnd == 0 ->
		{init_bind(Line,PatternVars,{nil,Line}),
		 {tuple,Line,[{atom,Line,FunName},{integer,Line,Arity}]},
		 Counter};
	   true ->
		{init_bind(Line,PatternVars,{var,Line,make_bnd(CurrentBnd)}),
		 {tuple,Line,[{atom,Line,'fun'},{integer,Line,Arity}]},
		 Counter}
	end,
    InitBinding = {match,Line,{var,Line,make_bnd(Cnt)},Bind},
    {NewBody, FinalCnt, FinalVars} =
	transform_body(Body,TagData,PatternVars,Cnt,Cnt+1,true),
    {{clause, Line, Patterns, Guards, [InitBinding | NewBody]}, 
     FinalCnt, FinalVars}.

transform_body(Body,TagData,BoundVars,CurrentBnd,NextCnt,IsLast) ->
    transform_body_(Body,[],NextCnt,BoundVars,TagData,CurrentBnd,true,IsLast).

transform_body_([Expr|Exprs],Acc,Cnt,BVars,TagData,ActiveBnd,IsFirst,LastBranch) ->
    Line = element(2, Expr),
    BndVar = make_bnd(ActiveBnd),
    LocalLast =  (Exprs == []),
    IsLast = LastBranch andalso LocalLast,

    {TransformedExpr, NewCnt, ExprVars} = 
	transform_expr(Expr, BVars, ActiveBnd, Cnt, IsLast),

    %% {StepCall,TagData1} = make_step_call(Expr,BndVar,TagData,IsFirst,IsLast),
    {StepCall,TagData1} = make_step_call(TransformedExpr,BndVar,TagData,IsFirst,IsLast),

    %% Check for new variables
    AddedVars = ExprVars -- BVars,
    case AddedVars of
	[] ->
	    %% No new variables, continue with same binding
	    transform_body_(Exprs, Acc ++ StepCall,  %% ++[TransformedExpr]
			    NewCnt,ExprVars,
			    TagData1, ActiveBnd,false,LastBranch);
	_ when LocalLast ->
	    %% Last expression with new vars - don't add binding update
	    %% because it would become the return value
	    transform_body_(Exprs, Acc ++ StepCall,  %% ++[TransformedExpr]
			    NewCnt,ExprVars,
			    TagData1,ActiveBnd,false,LastBranch);
	_ ->
	    %% New variables, create binding update
	    NextBnd = make_bnd(NewCnt),
	    BindingExpr = update_bind(Line, NextBnd, BndVar, AddedVars),
	    transform_body_(Exprs, Acc++StepCall++[BindingExpr],  %% TransformedExpr,
			    NewCnt+1, ExprVars,
			    TagData1,NewCnt,false,LastBranch)
    end;
transform_body_([],Acc,Cnt,BVars,_TagData,_ActiveBnd,_IsFirst,_LastBranch) ->
    {Acc, Cnt, BVars}.


%% transform_expr returns {TransformedExpr, NextCounter, BoundVars}
transform_expr({match, Line, Pattern, Expr}, BoundVars, CurrentBnd, Counter, _IsLast) ->
    {NewExpr, NextCnt, ExprVars} = transform_expr(Expr, BoundVars, CurrentBnd, Counter,  false),
    PatternVars = extract_vars([Pattern]),
    AllVars = lists:usort(PatternVars ++ ExprVars),
    {{match, Line, Pattern, NewExpr}, NextCnt, AllVars};

transform_expr({'case', Line, Expr, Clauses}, BoundVars, CurrentBnd, Counter, IsLast) ->
    {NewExpr, NextCnt, ExprVars} = transform_expr(Expr, BoundVars, CurrentBnd, Counter, false),

    %% Transform all clauses, each starts from NextCnt
    {NewClauses, MaxCnt, ClauseVarsList} =
	lists:foldl(
	  fun(Clause, {AccClauses, MaxC, VarsList}) ->
		  {NewClause, ClauseCnt, ClauseVars} =
		      transform_clause_branch(Clause, ExprVars, NextCnt - 1, NextCnt, IsLast),
		  {AccClauses ++ [NewClause],
		   max(MaxC, ClauseCnt),
		   VarsList ++ [ClauseVars]}
	  end, {[], NextCnt, []}, Clauses),

    %% Find common variables from all branches
    CommonVars = find_common_vars(ClauseVarsList),
    {{'case', Line, NewExpr, NewClauses}, MaxCnt, CommonVars};

transform_expr({'if', Line, Clauses}, BoundVars, CurrentBnd, Counter, IsLast) ->
    {NewClauses, MaxCnt, ClauseVarsList} =
	lists:foldl(
	  fun(Clause, {AccClauses, MaxC, VarsList}) ->
		  {NewClause, ClauseCnt, ClauseVars} =
		      transform_clause_branch(Clause, BoundVars, CurrentBnd, MaxC, IsLast),
		  {AccClauses ++ [NewClause],
		   max(MaxC, ClauseCnt),
		   VarsList ++ [ClauseVars]}
	  end, {[], Counter, []}, Clauses),

    CommonVars = find_common_vars(ClauseVarsList),
    {{'if', Line, NewClauses}, MaxCnt, CommonVars};

transform_expr({'receive', Line, Clauses}, BoundVars, CurrentBnd, Counter, IsLast) ->
    {NewClauses, MaxCnt, ClauseVarsList} =
	lists:foldl(
	  fun(Clause, {AccClauses, MaxC, VarsList}) ->
		  {NewClause, ClauseCnt, ClauseVars} =
		      transform_clause_branch(Clause, BoundVars, CurrentBnd, MaxC, IsLast),
		  {AccClauses ++ [NewClause],
		   max(MaxC, ClauseCnt),
		   VarsList ++ [ClauseVars]}
	  end, {[], Counter, []}, Clauses),

    CommonVars = find_common_vars(ClauseVarsList),
    {{'receive', Line, NewClauses}, MaxCnt, CommonVars};

transform_expr({'receive', Line, Clauses, After, AfterBody}, BoundVars, CurrentBnd, Counter, IsLast) ->
    {NewClauses, MaxCnt1, ClauseVarsList} =
	lists:foldl(
	  fun(Clause, {AccClauses, MaxC, VarsList}) ->
		  {NewClause, ClauseCnt, ClauseVars} =
		      transform_clause_branch(Clause, BoundVars, CurrentBnd, MaxC, IsLast),
		  {AccClauses ++ [NewClause],
		   max(MaxC, ClauseCnt),
		   VarsList ++ [ClauseVars]}
	  end, {[], Counter, []}, Clauses),

    {NewAfterBody, MaxCnt2, AfterVars} = 
	transform_body(AfterBody,false,BoundVars, CurrentBnd, MaxCnt1, IsLast),
    CommonVars = find_common_vars(ClauseVarsList ++ [AfterVars]),
    {{'receive', Line, NewClauses, After, NewAfterBody}, MaxCnt2, CommonVars};

transform_expr({'try', Line, Body, CaseClauses, CatchClauses, AfterBody}, BoundVars, CurrentBnd, Counter, IsLast) ->
    {NewBody, Cnt1, BodyVars} = 
	transform_body(Body,false,BoundVars,CurrentBnd,Counter,false),

    {NewCaseClauses, MaxCnt2, CaseVarsList} =
	lists:foldl(
	  fun(Clause, {AccClauses, MaxC, VarsList}) ->
		  {NewClause, ClauseCnt, ClauseVars} =
		      transform_clause_branch(Clause, BodyVars, Cnt1 - 1, Cnt1, IsLast),
		  {AccClauses ++ [NewClause],
		   max(MaxC, ClauseCnt),
		   VarsList ++ [ClauseVars]}
	  end, {[], Cnt1, []}, CaseClauses),

    {NewCatchClauses, MaxCnt3, CatchVarsList} =
	lists:foldl(
	  fun(Clause, {AccClauses, MaxC, VarsList}) ->
		  {NewClause, ClauseCnt, ClauseVars} =
		      transform_clause_branch(Clause, BoundVars, MaxCnt2 - 1, MaxCnt2, IsLast),
		  {AccClauses ++ [NewClause],
		   max(MaxC, ClauseCnt),
		   VarsList ++ [ClauseVars]}
	  end, {[], MaxCnt2, []}, CatchClauses),

    {NewAfterBody, Cnt4, _AfterVars} =
	transform_body(AfterBody,false,BoundVars, MaxCnt3 - 1, MaxCnt3, IsLast),
    CommonVars = find_common_vars(CaseVarsList ++ CatchVarsList),
    {{'try', Line, NewBody, NewCaseClauses, NewCatchClauses, NewAfterBody}, Cnt4, CommonVars};

transform_expr({block, Line, Body}, BoundVars, CurrentBnd, Counter, IsLast) ->
    {NewBody, NextCnt, NewVars} = 
	transform_body(Body,false,BoundVars,CurrentBnd,Counter,IsLast),
    {{block, Line, NewBody}, NextCnt, NewVars};

transform_expr({call, Line, Fun, Args}, BoundVars, CurrentBnd, Counter, _IsLast) ->
    {NewArgs, NextCnt, _} =
	lists:foldl(
	  fun(Arg, {AccArgs, Cnt, _Vars}) ->
		  {NewArg, NewCnt, _ArgVars} = transform_expr(Arg, BoundVars, CurrentBnd, Cnt, false),
		  {AccArgs ++ [NewArg], NewCnt, BoundVars}
	  end, {[], Counter, BoundVars}, Args),
    {{call, Line, Fun, NewArgs}, NextCnt, BoundVars};

transform_expr({op, Line, Op, Left, Right}, BoundVars, CurrentBnd, Counter, _IsLast) ->
    {NewLeft, Cnt1, _} = transform_expr(Left, BoundVars, CurrentBnd, Counter,false),
    {NewRight, Cnt2, _} = transform_expr(Right, BoundVars, CurrentBnd, Cnt1,false),
    {{op, Line, Op, NewLeft, NewRight}, Cnt2, BoundVars};

transform_expr({op, Line, Op, Arg}, BoundVars, CurrentBnd, Counter, _IsLast) ->
    {NewArg, NextCnt, _} = transform_expr(Arg, BoundVars, CurrentBnd, Counter,false),
    {{op, Line, Op, NewArg}, NextCnt, BoundVars};

transform_expr({cons, Line, Head, Tail}, BoundVars, CurrentBnd, Counter, _IsLast) ->
    {NewHead, Cnt1, _} = transform_expr(Head, BoundVars, CurrentBnd, Counter,false),
    {NewTail, Cnt2, _} = transform_expr(Tail, BoundVars, CurrentBnd, Cnt1, false),
    {{cons, Line, NewHead, NewTail}, Cnt2, BoundVars};

transform_expr({tuple, Line, Elements}, BoundVars, CurrentBnd, Counter, _IsLast) ->
    {NewElements, NextCnt, _} =
	lists:foldl(
	  fun(E, {AccElems, Cnt, _Vars}) ->
		  {NewE, NewCnt, _} = transform_expr(E, BoundVars, CurrentBnd, Cnt, false),
		  {AccElems ++ [NewE], NewCnt, BoundVars}
	  end, {[], Counter, BoundVars}, Elements),
    {{tuple, Line, NewElements}, NextCnt, BoundVars};

transform_expr({'fun', Line, {clauses, Clauses}}, BoundVars, CurrentBnd, Counter, _IsLast) ->
    {NewClauses, Counter1, _Vars1} = transform_clauses(Clauses, 'fun', CurrentBnd, Counter),
    {{'fun', Line, {clauses, NewClauses}}, Counter1, BoundVars};

transform_expr(Expr, BoundVars, _CurrentBnd, Counter, _IsLast) ->
    {Expr, Counter, BoundVars}.

%% Transform a case/if/receive/try clause
transform_clause_branch({clause, Line, Patterns, Guards, Body},BoundVars,CurrentBnd,Counter,IsLast) ->
    ClauseVars = extract_vars(Patterns),
    AllVars = lists:usort(ClauseVars ++ BoundVars),

    case ClauseVars of
	[] ->
	    %% No new vars from pattern
	    {NewBody, NextCnt, FinalVars} = 
		transform_body(Body,false,AllVars,CurrentBnd,Counter,IsLast),
	    {{clause, Line, Patterns, Guards, NewBody}, NextCnt, FinalVars};
	_ ->
	    %% New vars from pattern, create initial binding
	    CurrentBndVar = make_bnd(CurrentBnd),
	    NextBndVar = make_bnd(Counter),
	    InitBinding = update_bind(Line, NextBndVar, CurrentBndVar, ClauseVars),

	    {NewBody, NextCnt, FinalVars} = 
		transform_body(Body,false,AllVars,Counter,Counter+1,IsLast),
	    {{clause, Line, Patterns, Guards, [InitBinding | NewBody]}, NextCnt, FinalVars}
    end.

%% Find variables common to all branches
find_common_vars([]) -> [];
find_common_vars([First | Rest]) ->
    lists:foldl(
      fun(Vars, Common) ->
	      lists:filter(fun(V) -> lists:member(V, Vars) end, Common)
      end, First, Rest).

extract_vars(Patterns) ->
    lists:usort(lists:flatmap(fun extract_vars_from_pattern/1, Patterns)).

extract_vars_from_pattern({var, _Line, Name}) when Name =/= '_' ->
    [Name];
extract_vars_from_pattern({match, _Line, Left, Right}) ->
    extract_vars_from_pattern(Left) ++ extract_vars_from_pattern(Right);
extract_vars_from_pattern({cons, _Line, Head, Tail}) ->
    extract_vars_from_pattern(Head) ++ extract_vars_from_pattern(Tail);
extract_vars_from_pattern({tuple, _Line, Elements}) ->
    lists:flatmap(fun extract_vars_from_pattern/1, Elements);
extract_vars_from_pattern({record, _Line, _Name, Fields}) ->
    lists:flatmap(fun({record_field, _, _, Pattern}) ->
        extract_vars_from_pattern(Pattern)
    end, Fields);
extract_vars_from_pattern(_) ->
    [].

make_bnd(I) ->
    list_to_atom("__BND_" ++ integer_to_list(I) ++ "__").

make_step_call(Expr,BndVar,TagData,IsFirst,IsLast) ->
    Line = case element(2, Expr) of
	       {Ln,_Pos} -> Ln;
	       Ln -> Ln
	   end,
    ExprType = expr_type(Expr),
    if IsFirst andalso element(1, TagData) =:= tuple -> %% function start
	    if IsLast andalso (ExprType =:= call) -> %% tail call
		    {[step__call({tuple,0,[{atom,0,enter},TagData]},Line,BndVar),
		      step__call({atom, 0, leave}, Line, BndVar),
		      Expr
		     ], step};
	       IsLast andalso (ExprType =:= expr) -> %% return
		    {[step__call({tuple,0,[{atom,0,enter},TagData]},Line,BndVar),
		      step__call({tuple,0,[{atom,0,leave},Expr]},Line,BndVar)],
		     step};
	       true ->
		    {[step__call({tuple,0,[{atom,0,enter},TagData]},Line,BndVar), Expr],
		     step}
	    end;
       IsLast andalso (ExprType =:= call) ->
	    {[step__call({atom, 0, leave},Line,BndVar), Expr], step}; %% tail call
       IsLast andalso (ExprType =:= expr) ->
	    {[step__call({tuple,0,[{atom,0,leave},Expr]},Line,BndVar)], step};
       true ->
	    {[step__call({atom, 0, step},Line,BndVar),Expr], step }
    end.

step__call(Tag, Line, BndVar) ->
    {call,0,{atom,0,'step__'}, [Tag,{integer,0,Line},{var,0,BndVar}]}.


expr_type({'case', _Line, _Expr, _Clauses}) -> branch;
expr_type({'if', _Line, _Clauses}) -> branch;
expr_type({'receive', _Line, _Clauses}) -> branch;
expr_type({'receive', _Line, _Clauses, _After, _AfterBody}) -> branch;
expr_type({'try', _Line, _Body, _caseClasuse, _CatchClauses, _AfterBody}) -> branch;
expr_type({block, _Line, _Body}) -> expr;
expr_type({call, _Line, _Fun, _Args}) -> call;
expr_type({op, _Line, _Op, _Left, _Right}) -> expr;
expr_type({op, _Line, _Op, _Arg}) ->   expr;
expr_type({cons, _Line, _H, _T}) ->   expr;
expr_type({tuple, _Line, _Es}) ->   expr;
expr_type({'fun', _Line, _Cs}) ->   expr;
expr_type({match, _Line, _Pat, _Expr}) -> expr;
expr_type(_) -> expr.


make_step_function(Options) ->
    Filename = proplists:get_value(filename,Options,"*unknown*"),
    Module = proplists:get_value(module,Options,undefined),
    Info =
	{map,0,[
		{map_field_assoc,0,{atom,0,module},{atom,0,Module}},
		{map_field_assoc,0,{atom,0,filename},{string,0,Filename}}
	       ]},
    {function, 0, step__, 3,
     [{clause, 0, [{var,0,'Tag'},{var,0,'Line'},{var,0,'Bindings'}], [],
       [
	{call, 0,
	 {remote, 0, {atom, 0, step}, {atom, 0, step}},
	 [{var,0,'Tag'},{var,0,'Line'},Info,{var, 0, 'Bindings'}]}
       ]}
     ]}.

init_bind(Line,PatternVars,Tail) ->
    add_vars(Line,PatternVars,Tail).

update_bind(Line, NextBnd, CurrentBnd, NewVars) ->
    {match, Line, {var, Line, NextBnd},
     add_vars(Line, NewVars, {var, Line, CurrentBnd})}.

add_vars(Line, [V|Vars], Tail) ->
    B = {cons,Line,{atom,Line,V},{var,Line,V}},
    Tail1 = {cons, Line, B, Tail},
    add_vars(Line, Vars, Tail1);
add_vars(_Line, [], Tail) ->
    Tail.
