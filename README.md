# step

step callbacks

On function entry / a new stack frame
then step is called like:

    step__({enter,{Func,Arity}}, Line, Bound)

When a function returns then:
     
    step__({leave, ReturnValue}, Line, Bound)

The step function MUST return the ReturnValue, but Optionally
return any value.

For tail calls return is not called, instead:

    step__(leave, Line, Bound)

Other step are called like:

    step__(expr, Line, Bound)

The generated step function above call the step_debug module:

    step__(Tag, Line, Bound) ->
    	Info = #{ filename => Filename, module => Module },
    	step_debug:step(Tag, Line, Info, Bound).
