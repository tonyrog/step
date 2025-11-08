-module(example2).
-compile({parse_transform, step_transform}).
-export([test/2]).

test(A, B) ->
    if A < B ->
	    if B < 3 -> 1;
	       B > 8 -> 2;
	       B == 5 -> 3
	    end;
       A > B ->
	    if B < 5 -> 4;
	       B > 6 -> 5;
	       B == 6 -> 6;
	       true -> 7
	    end;
       true ->
	    8
    end.
