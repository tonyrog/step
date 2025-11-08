-module(test_case).
-compile({parse_transform, step_transform}).
-export([f/1]).

f(X) ->
    Z = case X of
	    1 -> Y = 1, X + Y;
	    _ -> Y = 3, X
	end,
    A = Y + 1,
    B = Z,
    {A,B}.
