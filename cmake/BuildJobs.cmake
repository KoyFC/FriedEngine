# fried_build_jobs(<out_variable>): how many compilers a build started from
# here runs at once, as FriedCore works it out: CMAKE_BUILD_PARALLEL_LEVEL, or
# one per processor and no more than one for every 2 GiB of memory. --parallel
# without a number gives Makefiles no limit.
function(fried_build_jobs out_variable)
    if("$ENV{CMAKE_BUILD_PARALLEL_LEVEL}" MATCHES "^[1-9][0-9]*$")
        set(${out_variable} $ENV{CMAKE_BUILD_PARALLEL_LEVEL} PARENT_SCOPE)
        return()
    endif()
    cmake_host_system_information(RESULT _jobs QUERY NUMBER_OF_LOGICAL_CORES)
    cmake_host_system_information(RESULT _memory QUERY TOTAL_PHYSICAL_MEMORY)
    math(EXPR _for_memory "(${_memory} + 1024) / 2048")
    if(_memory GREATER 0 AND _for_memory LESS _jobs)
        set(_jobs ${_for_memory})
    endif()
    if(_jobs LESS 1)
        set(_jobs 1)
    endif()
    set(${out_variable} ${_jobs} PARENT_SCOPE)
endfunction()
