// virtualthreads, eco-multi table (SPEC.md, annex A.15). C#'s light tasks are in its standard
// library (§6.4 names no library for C#: level 1), and A.15 fixes the calls of each language, so
// this is the program of the multi table (multi/csharp): main calls the async method Work directly
// n times (no Task.Run), all tasks alive together; task i awaits the task of a closed latch, a
// TaskCompletionSource created with TaskCreationOptions.RunContinuationsAsynchronously, then adds i
// to a shared sum (Interlocked.Add). Once the n tasks are started, main opens the latch (SetResult,
// which queues every waiting task on the thread pool), awaits the n tasks with Task.WhenAll and
// prints the sum. Default runtime: the thread pool sizes itself from the processors .NET sees
// (DOTNET_PROCESSOR_COUNT, set by the bench from BENCH_CPU); the program does not read BENCH_CPU.

class VirtualThreads
{
    static readonly TaskCompletionSource latch = new(TaskCreationOptions.RunContinuationsAsynchronously);
    static long sum;

    static async Task Work(long i)
    {
        await latch.Task;
        Interlocked.Add(ref sum, i);
    }

    static async Task Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 1_000_000;
        var tasks = new Task[n];
        for (int i = 0; i < n; i++)
        {
            tasks[i] = Work(i);
        }
        latch.SetResult();
        await Task.WhenAll(tasks);
        Console.WriteLine($"virtual threads: {n}, sum: {sum}");
    }
}
