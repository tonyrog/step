%% @author Tony Rogvall <tony@rogvall.se>
%%% @copyright (C) 2025, Tony Rogvall
%%% @doc
%%%    Equalities and Inequalities
%%% @end
%%% Created : 26 Oct 2025 by Tony Rogvall <tony@rogvall.se>

-module(iequ).


-export([new/0]).
-export([add/1, add/2, add/4]).
-export([get_list/3]).
-export([is/2, is/4]).
-export([test/0]).
%%
-export([getnl/3, getvl/3]).
-export([test1/0]).

-define(SET, ordsets).
%%-define(SET, sets).

-if(?SET == ordsets).
-define(SET_TYPE(T), ordsets:ordset(T)).
-define(SETS_TO_LIST(S), ordsets:to_list((S))).
-else.
-define(SET_TYPE(T), sets:set(T)).
-define(SETS_TO_LIST(S), sets:to_list((S))).
-endif.

-type var() :: atom().
-type literal() :: number().
-type arg() :: var() | literal().
-type sel() :: v | n.
-type ineqop() :: '<'|'=<'|'>'|'>='.
-type eqop() :: '=='|'/='.
-type relop() :: ineqop() | eqop().
-type relation() :: {Op::relop(), A::arg(), B::arg()}.
-type relset() :: ?SET_TYPE(arg()).
-type rel() :: #{ {path} => [relation()],
		  {Var::var(),Op::relop()} => relset() }.


%% lookup values B that A Op B 
-spec get_op(Op::relop(),Sel::sel(),A::var(),R::rel()) -> relset().
get_op(Op,Sel,A,R) ->
    maps:get({A,Op,Sel}, R, ?SET:new()).

-spec clr_op(Op::relop(),Sel::sel(),A::var(),R::rel()) -> rel().
clr_op(Op,Sel,A,R) when is_atom(A) ->
    maps:remove({A,Op,Sel}, R).

-spec set_op(Op::relop(),Sel::sel(),A::var(),Set::relset(), R::rel()) -> rel().
set_op(Op,Sel,A,Set,R) when is_atom(A) ->
    case ?SET:is_empty(Set) of
	true ->
	    maps:remove({A,Op,Sel}, R);
	false ->
	    maps:put({A,Op,Sel}, Set, R)
    end.


-spec getv(A::var(),Op::relop(),R::rel()) -> relset().
getv(A,Op,R) -> get_op(Op,v,A,R).

-spec getvl(A::var(),Op::relop(),R::rel()) -> [arg()].
-if(?SET == ordsets).
getvl(A,Op,R) -> ?SET:to_list(get_op(Op,v,A,R)).
-else.
getvl(A,Op,R) -> lists:sort(?SET:to_list(get_op(Op,v,A,R))).
-endif.

-spec getn(A::var(),Op::relop(),R::rel()) -> relset().
getn(A,Op,R) -> get_op(Op,n,A,R).

-spec getnl(A::var(),Op::relop(),R::rel()) -> [arg()].
-if(?SET == ordsets).
getnl(A,'/=',R) ->
    ?SET:to_list(getn(A,'/=',R));
getnl(A,Op,R) ->
    ?SET:to_list(getn(A,Op,R)).
-else.
getnl(A,'/=',R) ->
    lists:sort(?SET:to_list(getn(A,'/=',R)));
getnl(A,Op,R) ->
    lists:sort(?SET:to_list(getn(A,Op,R))).
-endif.

setv(Op,A,Set,R) when is_atom(A) ->
    set_op(Op,v,A,Set,R).

setn(Op,A,Val,R) when is_number(Val), Op =/= '/=' ->
    Set = ?SET:from_list([Val]),
    set_op(Op,n,A,Set,R).

putv(Op,A,B,R) when is_atom(A) ->
    Set = getv(A,Op,R),
    setv(Op,A,?SET:add_element(B,Set),R).

delv(Op,A,B,R) when is_atom(A) ->
    Set = getv(A,Op,R),
    case ?SET:is_element(B, Set) of
	true ->
	    setv(Op,A,?SET:del_element(B,Set),R);
	false ->
	    R
    end.

-spec clrn(Op::relop(),A::var(),R::rel()) -> rel().
clrn(Op,A,R) ->
    clr_op(Op,n,A,R).

-spec clrv(Op::relop(),A::var(),R::rel()) -> rel().
clrv(Op,A,R) ->
    clr_op(Op,v,A,R).


-spec get_list(A::var(),Op::relop(),R::rel()) -> list(arg()).
get_list(A,'=<',R) ->
    lists:usort(getnl(A,'=<',R) ++ getvl(A,'=<',R) ++
		    getnl(A,'==',R) ++ getvl(A,'==',R));
get_list(A,'>=',R) ->
    lists:usort(getnl(A,'>=',R) ++ getvl(A,'>=',R) ++
		    getnl(A,'==',R) ++ getvl(A,'==',R));
get_list(A,Op,R) ->
    getnl(A,Op,R) ++ getvl(A,Op,R).


test() ->
    eunit:test(iequ_test, [verbose]).

test1() ->
    add([{'=<', a, b}, {'=<', b, c}], new()).


-spec new() -> rel().
new() ->
    #{ {path}=>[] }.

-spec add([relation()]) -> rel().
add(Ops) when is_list(Ops) ->
    add(Ops, new()).

-spec add([relation()]|relation(), R::rel()) ->
	  rel().
add([{Op,A,B}|Ops], R) ->
    R1 = add(Op, A, B, R),
    add(Ops, R1);
add({Op,A,B}, R) ->
    add(Op, A, B, R);
add([], R) ->
    R#{ {path}=>[] }.

-spec add(Op::relop(), A::arg(), B::arg(), R::rel()) ->
	  rel().

add('==', A, A, R) ->
    R;
add(Op, A, B, R) ->
    Path = [{Op,A,B} | maps:get({path}, R, [])],
    add_(Op, A, B, R#{ {path} => Path}).

-define(contradiction(R), throw({contradiction,maps:get({path},(R))})).

add_(Op, A, B, R) when is_atom(A), is_atom(B) ->
    true = is_op(Op),
    RevOp = reverse_op(Op),
    R1 = addv(Op,A,B,R),
    addv(RevOp,B,A, R1);
add_(Op, A, B, R) when is_atom(A), is_number(B) ->
    true = is_op(Op),
    addn(Op, A, B, R);
add_(Op, A, B, R) when is_number(A), is_atom(B) ->
    true = is_op(Op),
    RevOp = reverse_op(Op),
    addn(RevOp, B, A, R);
add_(Op, A, B, R) when is_number(A), is_number(B) ->
    Val = case Op of
	      '<'  -> A < B;
	      '=<' -> A =< B;
	      '>'  -> A > B;
	      '>='  -> A >= B;
	      '=='  -> A == B;
	      '/='  -> A /= B
	  end,
    if not Val -> ?contradiction(R);
       true -> R
    end.

%% a == a           ok
%% a <= a           ok
%% a >= a           ok
%% a >  a           contradiction
%% a <  a           contradiction
%% a != a           contradiction
addv(Op, A, A, R) ->
    case Op of
	'==' -> R;
	'>=' -> R;
	'=<' -> R;
	'/=' -> ?contradiction(R);
	'<' -> ?contradiction(R);
	'>' -> ?contradiction(R)
    end;
addv(Op, A, B, R) ->
    true = is_op(Op),
    AB = is(Op, A, B, R),
    case AB of
	true ->
	    R;  %% already
	undefined ->
	    addv_(Op, A, B, R)
    end.

%% a <  b   b <  a    contradiction
%% a <  b   b <= a    contradiction
%% a <  b   b == a    contradiction
%% a <  b   b != a    a < b   ignore?
%% a <  b   b <  c    a <  c
%% a <  b   b <= c    a <  c
%% a <  b   b == c    a <  c
%%
addv_('<', A, B, R) ->
    case is('<', B, A, R) of
	true -> ?contradiction(R);
	undefined -> ok
    end,
    case is('=<', B, A, R) of
	true ->  ?contradiction(R);
	undefined -> ok
    end,
    case is('==', B, A, R) of
	true ->  ?contradiction(R);
	undefined -> ok
    end,
    R0 = putv('<', A, B, R),
    R1 = delv('/=', B, A, R0),
    R2 = trans('<', '<',  '<', A, B, R1),
    R3 = trans('<', '=<', '<', A, B, R2),
    R4 = trans('<', '==', '<', A, B, R3),
    R4;

%% a <= b   b <  a    contradiction
%% a <= b   b <= a    a == b 
%% a <= b   a != b    a <  b  (replace)
%% a <= b   b <= c    a <= c
%% a <= b   b <  c    a <  c
%% a <= b   b == c    a <= c
addv_('=<', A, B, R) ->
    case is('<', B, A, R) of
	true ->  ?contradiction(R);
	undefined -> ok
    end,
    case is('=<', B, A, R) of
	true ->
	    add('==', A, B, R);
	undefined ->
	    case is('/=', B, A, R) of
		true ->
		    R1 = delv('/=', B, A, R),
		    R2 = putv('<', A, B, R1),
		    R2;
		undefined ->
		    R1 = putv('=<', A, B, R),
		    R2 = trans('=<', '=<',  '=<', A, B, R1),
		    R3 = trans('=<', '<',  '<', A, B, R2),
		    R4 = trans('=<', '==',  '=<', A, B, R3),
		    R4
	    end
    end;

%% a >  b   b >  a    contradiction
%% a >  b   b >= a    contradiction
%% a >  b   b == a    contradiction
%% a >  b   b != a    a >  b  skip
%% a >  b   b >  c    a >  c
%% a >  b   b >= c    a >  c    
%% a >  b   b == c    a >  c
addv_('>', A, B, R) ->
    case is('>', B, A, R) of
	true ->  ?contradiction(R);
	undefined -> ok
    end,
    case is('>=', B, A, R) of
	true ->  ?contradiction(R);
	undefined -> ok
    end,
    case is('==', B, A, R) of
	true ->  ?contradiction(R);
	undefined -> ok
    end,
    R0 = putv('>', A, B, R),
    R1 = delv('/=', B, A, R0),
    R2 = trans('>', '>',  '>', A, B, R1),
    R3 = trans('>', '>=', '>', A, B, R2),
    R4 = trans('>', '==', '>', A, B, R3),
    R4;

%% a >= b   b >  a    contradiction
%% a >= b   b >= a    a == b
%% a >= b   b != a    a >  b  (replace)
%% a >= b   b >= c    a >= c
%% a >= b   b >  c    a >  c
%% a >= b   b == c    a >= c
addv_('>=', A, B, R) ->
    case is('>', B, A, R) of
	true -> ?contradiction(R);
	undefined -> ok
    end,
    case is('>=', B, A, R) of
	true ->
	    add('==', A, B, R);
	undefined ->
	    case is('/=', B, A, R) of
		true ->
		    R1 = delv('/=', B, A, R),
		    R2 = putv('>', A, B, R1),
		    R2;
		undefined ->
		    R1 = putv('>=', A, B, R),
		    R2 = trans('>=', '>=',  '>=', A, B, R1),
		    R3 = trans('>=', '>',  '>', A, B, R2),
		    R4 = trans('>=', '==',  '>=', A, B, R3),
		    R4
	    end
    end;
%% a == b   a <  b    contradiction
%% a == b   a >  b    contradiction
%% a == b   a != b    contradiction
%% a == b   a >= b    remove a >= b 
%% a == b   a =< b    remove a =< b
%% a == b   b == c    a == c
%% a == b   b /= c    a /= c
%% a == b   b <  c    a <  c
%% a == b   b <= c    a <= c
%% a == b   b >  c    a >  c
%% a == b   b >= c    a >= c
%%
%% (a = b), (b = a), (a = c), (c = a)
%% 
%%  b = c => addv(==, a, c), trans addv(==, c, a)
%%           addv(==, c, a)  already?
%%
addv_('==', A, B, R) ->
    case is('/=', A, B, R) of
	true -> ?contradiction(R);
	undefined -> ok
    end,
    case is('<', A, B, R) of
	true -> ?contradiction(R);
	undefined -> ok
    end,
    case is('>', A, B, R) of
	true -> ?contradiction(R);
	undefined -> ok
    end,
    R1 = case is('>=', A, B, R) of
	     true ->
		 delv('>=', A, B, R);
	     undefined ->
		 R
	 end,
    R2 = case is('=<', A, B, R1) of
	     true ->
		 delv('=<', A, B, R1);
	     undefined ->
		 R1
	 end,
    R3 = putv('==', A, B, R2),
    R4 = trans('==', '==', '==', A, B, R3),
    R5 = trans('==', '/=', '/=', A, B, R4),
    R6 = trans('==', '<',  '<',  A, B, R5),
    R7 = trans('==', '=<', '=<', A, B, R6),
    R8 = trans('==', '>',  '>',  A, B, R7),
    R9 = trans('==', '>=', '>=', A, B, R8),
    R9;

%% a != b  a == b   contradiction
%% a != b  a <  b   a <  b  - ok
%% a != b  a >  b   a >  b  - ok
%% a != b  a <= b   a <  b  - replace
%% a != b  a >= b   a >  b  - replace
%% a != b  b != c   ok
addv_('/=', A, B, R) ->
    case is('==', A, B, R) of
	true -> ?contradiction(R);
	undefined -> ok
    end,
    case is('<', A, B, R) of
	true -> R; %% do not add A /= B
	undefined ->
	    case is('>', A, B, R) of
		true -> R; %% do not add A /= B
		undefined ->
		    case is('=<', A, B, R) of
			true ->
			    R1 = delv('=<', A, B, R),
			    putv('<', A, B, R1);
			undefined ->
			    case is('>=', A, B, R) of
				true ->
				    R1 = delv('>=', A, B, R),
				    putv('>', A, B, R1);
				undefined ->
				    R1 = putv('/=', A, B, R),
				    R2 = trans_neq(A, B, R1),
				    R2
			    end
		    end
	    end
    end.

%% A < B, B < C => A < C
trans(_Op1, Op2, Op, A, B, R) ->
    io:format(" : ~s ~s ~s\n", [A,_Op1,B]),
    ?SET:fold(
       fun(C, Ri) ->
	       io:format(" : ~s ~s ~s\n", [B,Op2,C]),
	       io:format("add_: ~s ~s ~s\n", [A,Op,C]),
	       add_(Op, A, C, Ri)
       end, R, getv(B,Op2,R)).

%% A /= B, A == X =>  X '/=' B
%% A /= B, B == X =>  A '/=' X
trans_neq(A, B, R) ->
    EqSetA = getv(A,'==',R),
    R1 = ?SET:fold(
	    fun(X, Ri) ->
		    addv('/=',X,B,Ri)
	    end, R, EqSetA),
    EqSetB = getv(B,'==',R1),
    ?SET:fold(
       fun(X,Ri) ->
	       addv('/=',A,X,Ri)
       end, R1, EqSetB).


-spec addn(Op::relop(), A::atom(), Val::number(), R::rel()) -> rel().
addn(Op, A, Val, R) ->
    AB = isn(Op, A, Val, R),
    case AB of
	true ->
	    R;  %% already
	undefined ->
	    addn_(Op, A, Val, R)
    end.    

addn_(Op, A, Val, R) ->
    case Op of
	'==' ->
	    add_numeric_equality(A, Val, R);
	'/=' ->
	    add_numeric_inequality(A, Val, R);
	_ ->
	    %% For <, >, =<, >= : optimize by keeping only min or max
	    case is_weaker_constraint(Op, Val, A, R) of
		true -> R;  %% Don't add weaker constraint
		false ->
		    R1 = add_numeric_bound(Op, A, Val, R),
		    %% Propagate numeric constraint transitively
		    transn(Op, A, Val, R1)
	    end
    end.

-spec is_op(Op::relop()) -> boolean().
is_op(Op) ->
    case Op of
	'<' -> true;
	'=<' -> true;
	'>' -> true;
	'>=' -> true;
	'==' -> true;
	'/=' -> true;
	_ -> false
    end.

%% return the operator when swapping arguments
-spec reverse_op(Op::relop()) -> relop().
reverse_op(Op) ->
    case Op of
	'<' -> '>';
	'=<' -> '>=';
	'>' -> '<';
	'>=' -> '=<';
	'==' -> '==';
	'/=' -> '/='
    end.

-spec is({Op::relop(), A::arg(), B::arg()}, R::rel()) ->
	  boolean() | undefined.
is({Op, A, B}, R) ->
    is(Op, A, B, R).

-spec is(Op::relop(), A::arg(), B::arg(), R::rel()) ->
	  boolean() | undefined.
is(Op, A, B, R) when is_atom(A), is_atom(B) ->
    true = is_op(Op),
    isv(Op,A,B,R);    
is(Op, A, B, R) when is_atom(A), is_number(B) ->
    true = is_op(Op),
    isn(Op,A,B,R);        
is(Op, A, B, R) when is_number(A), is_atom(B) ->
    true = is_op(Op),
    isn(reverse_op(Op),B,A,R);        
is(Op, A, B, _R) when is_number(A), is_number(B) ->
    case Op of
	'<'  -> A < B;
	'>'  -> A > B;
	'=<' -> A =< B;
	'>=' -> A >= B;
	'==' -> A == B;
	'/=' -> A /= B
    end.

isv(Op, A, B, R) -> %% both A and B are variables
    Set = getv(A,Op,R),
    case ?SET:is_element(B, Set) of
	true -> true;
	false -> undefined
    end.

isn(Op, A, Val, R) -> %% A is variable
    L = getnl(A,Op,R),
    number_member(Val, L).

number_member(Val, [Val1|_]) when Val == Val1 ->
    true;
number_member(Val, [_|L]) ->
    number_member(Val, L);
number_member(_Val, []) ->
    undefined.
    
%% Add numeric equality constraint (A == Number)
-spec add_numeric_equality(A::atom(), Val::number(), R::rel()) -> rel().
add_numeric_equality(A, Val, R) ->
    %% Check for contradiction with existing /= constraint
    case isn('/=', A, Val, R) of
	true -> ?contradiction(R);
	_ -> ok
    end,
    case isn('<', A, Val, R) of
	true -> ?contradiction(R);
	_ -> ok
    end,
    case isn('>', A, Val, R) of
	true -> ?contradiction(R);
	_ -> ok
    end,
    %% Check for contradiction with existing == constraint
    case getnl(A,'==',R) of
	[Val1] when Val1 /= Val -> ?contradiction(R);
	_ -> ok
    end,
    %% Set both >= and =< ??? to establish exact value
    R3 = setn('==',A,Val,R),
    %%R2 = setn('>=',A,Val,R1),
    %%R3 = setn('=<',A,Val,R2),
    %% Clear all /= constraints (they're all redundant with ==)
    R4 = clrn('/=',A,R3),
    io:format("R4 == ~p\n", [R4]),
    transn('==', A, Val, R4).

    

%% Add numeric inequality constraint (A /= Number)
-spec add_numeric_inequality(A::atom(), B::number(), R::rel()) -> rel().
add_numeric_inequality(A, B, R) ->
    %% Check for contradiction with existing == constraint
    case getnl(A,'==',R) of
	[B1] when B == B1 -> ?contradiction(R);
	_ ->
	    %% Check if /= is redundant given existing bounds
	    IsRedundant = lists:any(
			    fun(Op) ->
				    case getnl(A,Op,R) of
					[] -> false;
					[Val] -> is_neq_redundant(Op, Val, B)
				    end
			    end, ['<', '>', '=<', '>=']),
	    if IsRedundant -> 
		    R;
	       true ->
		    NeqSet = getn(A,'/=',R),
		    Set1 = ?SET:add_element(B, NeqSet),
		    set_op('/=',n,A,Set1,R)
	    end
    end.

%% Add numeric bound constraint (A < Number, A > Number, etc.)
add_numeric_bound(Op, A, Val, R) ->
    %% Check for contradictions first
    check_gt_lt_contradiction(Op, Val, A, R),

    %% Determine which value to keep based on min/max optimization
    NewVal = 
	case getnl(A,Op,R) of
	    [] -> Val;
	    [OldVal] ->
		case Op of
		    '<' -> min(OldVal, Val);   %% Keep minimum for <
		    '=<' -> min(OldVal, Val);  %% Keep minimum for =<
		    '>' -> max(OldVal, Val);   %% Keep maximum for >
		    '>=' -> max(OldVal, Val)   %% Keep maximum for >=
		end
	end,

    R1 = setn(Op,A,NewVal,R),

    %% Check if this creates an equality from bounds
    case check_equality_from_bounds(Op, NewVal, A, R1) of
	{create_eq, Val} ->
	    %% A >= Val and A =< Val means A == Val
	    setn('==',A,Val,R1);
	no_eq ->
	    %% Clean up cross-operator redundancies
	    R2 = cleanup_cross_operator(Op, NewVal, A, R1),
	    %% Clean up /= constraints that are now redundant
	    NeqSet = getn(A,'/=',R2),
	    NeqSet1 = ?SET:filter(
			fun(NeqVal) ->
				not is_neq_redundant(Op, NewVal, NeqVal)
			end, NeqSet),
	    set_op('/=',n,A,NeqSet1,R2)
    end.

%% Propagate numeric constraint transitively
%% When A Op Num is added, propagate to variables that relate to A
transn(Op, A, Num, R) ->
    case Op of
	'<' ->
	    %% A < Num: propagate to all X where X < A or X =< A
	    R1 = trans_numeric_reverse_('<', '<', A, Num, R),
	    trans_numeric_reverse_('<', '=<', A, Num, R1);
	'=<' ->
	    %% A =< Num: propagate to all X where X =< A or X < A
	    R1 = trans_numeric_reverse_('=<', '=<', A, Num, R),
	    trans_numeric_reverse_('=<', '<', A, Num, R1);
	'>' ->
	    %% A > Num: propagate to all X where X > A or X >= A
	    R1 = trans_numeric_reverse_('>', '>', A, Num, R),
	    trans_numeric_reverse_('>', '>=', A, Num, R1);
	'>=' ->
	    %% A >= Num: propagate to all X where X >= A or X > A
	    R1 = trans_numeric_reverse_('>=', '>=', A, Num, R),
	    trans_numeric_reverse_('>=', '>', A, Num, R1);
	'==' ->
	    trans_numeric_reverse_('==', '/=', A, Num, R)
    end.

%% Propagate numeric constraint in reverse direction
%% When A Op Num and X ReverseOp A, add X Op Num
-spec trans_numeric_reverse_(Op::ineqop(), ReverseOpOp::relop(), 
			     A::atom(), Num::number(), R::rel()) -> rel().
trans_numeric_reverse_(Op, ReverseOp, A, Num, R) ->
    %% Find all X where X ReverseOp A
    XSet = get_op(reverse_op(ReverseOp),v,A,R),
    ?SET:fold(
       fun(X, Ri) ->
	       ResOp = trans_result_op(ReverseOp, Op),
	       %%io:format("Ri = ~p\n", [Ri]),
	       %%io:format("addn(~s,~s,~w)\n", [ResOp,X,Num]),
	       %%timer:sleep(1000),
	       addn(ResOp, X, Num, Ri)
       end, R, XSet).

%% Determine the resulting operator from transitivity
trans_result_op('<', '<') -> '<';
trans_result_op('<', '=<') -> '<';
trans_result_op('=<', '=<') -> '=<';
trans_result_op('=<', '<') -> '<';
trans_result_op('>', '>') -> '>';
trans_result_op('>', '>=') -> '>';
trans_result_op('>=', '>=') -> '>=';
trans_result_op('>=', '>') -> '>';
trans_result_op('==', '==') -> '==';
trans_result_op('==', '/=') -> '/=';
trans_result_op('/=', '==') -> '/=';
trans_result_op(_, Op2) -> Op2.

%% Check if a /= constraint is redundant given a bound constraint
%% Returns true if NeqVal can never equal the variable given the bound
is_neq_redundant('<', BoundVal, NeqVal) -> NeqVal >= BoundVal;  %% A < BoundVal, so A /= NeqVal redundant if NeqVal >= BoundVal
is_neq_redundant('>', BoundVal, NeqVal) -> NeqVal =< BoundVal;  %% A > BoundVal, so A /= NeqVal redundant if NeqVal =< BoundVal
is_neq_redundant('=<', BoundVal, NeqVal) -> NeqVal > BoundVal;  %% A =< BoundVal, so A /= NeqVal redundant if NeqVal > BoundVal
is_neq_redundant('>=', BoundVal, NeqVal) -> NeqVal < BoundVal.  %% A >= BoundVal, so A /= NeqVal redundant if NeqVal < BoundVal

%% Check if the new constraint is weaker than existing related constraint
is_weaker_constraint(Op, Val, A, R) ->
    case Op of
	'>=' ->
	    %% Check if there's a stronger > constraint
	    case getnl(A,'>',R) of
		[] -> false;
		[GtVal] -> GtVal >= Val
	    end;
	'>' ->
	    %% Check if there's a stronger >= constraint
	    case getnl(A,'>=',R) of
		[] -> false;
		[GeVal] -> GeVal > Val
	    end;
	'=<' ->
	    %% Check if there's a stronger < constraint
	    case getnl(A,'<',R) of
		[] -> false;
		[LtVal] -> LtVal =< Val
	    end;
	'<' ->
	    %% Check if there's a stronger =< constraint
	    case getnl(A,'=<',R) of
		[] -> false;
		[LeVal] -> LeVal < Val
	    end
    end.

%% Check if >= and =< with same value creates ==
check_equality_from_bounds('>=', Val, A, R) ->
    case getnl(A,'=<',R) of
	[LeVal] when LeVal == Val -> {create_eq, Val};
	_ -> no_eq
    end;
check_equality_from_bounds('=<', Val, A, R) ->
    case getnl(A,'>=',R) of
	[GeVal] when GeVal == Val -> {create_eq, Val};
	_ -> no_eq
    end;
check_equality_from_bounds(_, _, _, _) -> no_eq.

%% Check for contradictions between > and <
check_gt_lt_contradiction('>', Val, A, R) ->
    case getnl(A,'<',R) of
	[LtVal] when LtVal =< Val ->
	    ?contradiction(R);
	_ -> ok
    end;
check_gt_lt_contradiction('<', Val, A, R) ->
    case getnl(A,'>',R) of
	[GtVal] when GtVal >= Val ->
	    ?contradiction(R);
	_ -> ok
    end;
check_gt_lt_contradiction(_, _, _, _) -> ok.

%% Clean up redundant cross-operator constraints
-spec cleanup_cross_operator(Op::ineqop(), Val::number(), 
			     A::atom(), R::rel()) -> rel().
cleanup_cross_operator('>=', Val, A, R) ->
    %% a >= Val makes a > X redundant if X < Val
    case getnl(A,'>',R) of
	[] -> R;
	[GtVal] when GtVal < Val -> clrn('>',A,R);
	_ -> R
    end;
cleanup_cross_operator('>', Val, A, R) ->
    %% a > Val makes a >= X redundant if X =< Val
    case getnl(A,'>=',R) of
	[] -> R;
	[GeVal] when GeVal =< Val -> clrn('>=',A,R);
	_ -> R
    end;
cleanup_cross_operator('=<', Val, A, R) ->
    %% a =< Val makes a < X redundant if X > Val
    case getnl(A,'<',R) of
	[] -> R;
	[LtVal] when LtVal > Val -> clrn('<',A,R);
	_ -> R
    end;
cleanup_cross_operator('<', Val, A, R) ->
    %% a < Val makes a =< X redundant if X >= Val
    case getnl(A,'=<',R) of
	[] -> R;
	[LeVal] when LeVal >= Val -> clrn('=<',A,R);
	_ -> R
    end.

