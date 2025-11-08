-module(test_if).

-compile({parse_transform, step_transform}).
-export([f/1]).

f(X) ->
    Z = if X > 1 -> if X+1 > 2 -> Y = 1, X + Y;
		       X+2 > 3 -> Y = 2, X
		    end;
	   X < 1 -> Y = 3
	end,
    A = Y + 1,
    B = Z,
    {A,B}.

    
