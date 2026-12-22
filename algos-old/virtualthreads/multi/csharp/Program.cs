// Virtual threads benchmark, C# version: async tasks on the thread pool (.NET has no virtual threads).
// n tasks each yield 10 times, delay 1 ms, then add their index to a sum; main awaits them all.
using System;
using System.Threading;
using System.Threading.Tasks;

class VirtualThreads
{
    static long sum;

    static async Task Work(long index)
    {
        for (int k = 0; k < 10; k++)
        {
            await Task.Yield();
        }
        await Task.Delay(1);
        Interlocked.Add(ref sum, index);
    }

    static async Task Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 100000;
        var tasks = new Task[n];
        for (int i = 0; i < n; i++)
        {
            tasks[i] = Work(i);
        }
        await Task.WhenAll(tasks);
        Console.WriteLine($"virtual threads: {n}, sum: {Interlocked.Read(ref sum)}");
    }
}
