%%% @author Tony Rogvall <tony@rogvall.se>
%%% @copyright (C) 2025, Tony Rogvall
%%% @doc
%%%    Test step_transform with fun
%%% @end
%%% Created :  2 Nov 2025 by Tony Rogvall <tony@rogvall.se>

-module(test_fun).

-compile({parse_transform, step_transform}).

-export([f/1]).

f(N) ->
    M = N + 1,
    L1 = lists:foldl(
	   fun(I, Acc) ->
		   N1 = 1+M+N,
		   case I of
		       1 -> [N1 | Acc];
		       K -> [K+N | Acc]
		   end
	   end, [], lists:seq(1, N)),
    L2 = lists:foldl(
	   fun(I, Acc) ->
		   N1 = 1*M*N,
		   case I of
		       1 -> [N1 | Acc];
		       K -> [K*N | Acc]
		   end
	   end, [], lists:seq(1, N)),
    L1 ++ L2.

	      
