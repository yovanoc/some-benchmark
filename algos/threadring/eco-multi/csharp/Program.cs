// threadring, eco-multi table (SPEC.md, annex A.14), ecosystem: SPEC.md §6.4 names no light-task
// library for C#, so its standard async tasks and System.Threading.Channels do the work (level 1).
// 503 async tasks, numbered 1 to 503, linked in a ring by 503 bounded channels of capacity 1. Task
// i reads channel i and writes token - 1 into channel i + 1, the last one into the first channel;
// the task that reads 0 signals its number on a channel of capacity 1 and ends. Each task is the
// direct call of an async method (no Task.Run). Main writes n into the first channel and prints the
// signaled number. Default runtime: the thread pool takes its size from the processors .NET sees
// (DOTNET_PROCESSOR_COUNT from BENCH_CPU=1: one), the program does not read BENCH_CPU.
using System.Threading.Channels;

static class ThreadRing
{
    const int Ring = 503;

    // Task id of the ring: it passes the token on, minus one, until it reads 0.
    static async Task Link(int id, ChannelReader<int> input, ChannelWriter<int> output, ChannelWriter<int> done)
    {
        while (true)
        {
            int token = await input.ReadAsync();
            if (token == 0)
            {
                await done.WriteAsync(id);
                return;
            }
            await output.WriteAsync(token - 1);
        }
    }

    static async Task Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 5000000;
        var channels = new Channel<int>[Ring];
        for (int i = 0; i < Ring; i++)
        {
            channels[i] = Channel.CreateBounded<int>(1);
        }
        var done = Channel.CreateBounded<int>(1);
        for (int i = 0; i < Ring; i++)
        {
            _ = Link(i + 1, channels[i].Reader, channels[(i + 1) % Ring].Writer, done.Writer);
        }
        await channels[0].Writer.WriteAsync(n);
        Console.WriteLine(await done.Reader.ReadAsync());
    }
}
