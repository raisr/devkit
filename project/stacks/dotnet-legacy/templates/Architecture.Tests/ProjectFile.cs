using System;
using System.Collections.Generic;
using System.Linq;

namespace Architecture.Tests
{
    /// <summary>One <c>.csproj</c> or <c>.esproj</c> under <c>src/</c>, with what it references.</summary>
    internal sealed class ProjectFile
    {
        /// <param name="name">The file name without its extension.</param>
        /// <param name="relativeDirectory">The directory, relative to <c>src/</c>, with <c>/</c> as separator.</param>
        /// <param name="location">What the directory makes the project.</param>
        /// <param name="projectReferences">The names of the projects it references.</param>
        /// <param name="packageReferences">The names of the packages it references.</param>
        /// <param name="fileReferences">
        /// The assemblies it references by <c>HintPath</c>. One from the GAC, such
        /// as <c>System.Web</c>, carries no path and looks exactly like the BCL, so
        /// it is not among them.
        /// </param>
        internal ProjectFile(
            string name,
            string relativeDirectory,
            ProjectLocation location,
            IReadOnlyList<string> projectReferences,
            IReadOnlyList<string> packageReferences,
            IReadOnlyList<string> fileReferences)
        {
            Name = name;
            RelativeDirectory = relativeDirectory;
            Location = location;
            ProjectReferences = projectReferences;
            PackageReferences = packageReferences;
            FileReferences = fileReferences;
        }

        internal string Name { get; }

        internal string RelativeDirectory { get; }

        internal ProjectLocation Location { get; }

        internal IReadOnlyList<string> ProjectReferences { get; }

        internal IReadOnlyList<string> PackageReferences { get; }

        internal IReadOnlyList<string> FileReferences { get; }

        /// <summary>
        /// A project in <c>src/Tests/</c>. It carries the name of the project under
        /// test, such as <c>Acme.Core.Infrastructure.Tests.Unit</c>, and is never a
        /// layer for that: <c>dotnet.layout</c> leaves test projects unrestricted.
        /// </summary>
        internal bool IsTest => Location == ProjectLocation.Tests;

        /// <summary>The suffix of the one test library <c>dotnet.tests</c> allows.</summary>
        internal const string TestLibrarySuffix = ".Testing";

        /// <summary>
        /// A project in <c>src/Tests/</c> that holds helpers for test projects, not
        /// tests: <c>&lt;Name&gt;.Testing</c> under <c>dotnet.tests</c>.
        /// </summary>
        internal bool IsTestLibrary => IsTest && Name.EndsWith(TestLibrarySuffix, StringComparison.Ordinal);

        internal bool IsContracts => !IsTest && Name.EndsWith(".Contracts", StringComparison.Ordinal);

        internal bool IsDomain => !IsTest && Name.EndsWith(".Domain", StringComparison.Ordinal);

        internal bool IsApplication => !IsTest && Name.EndsWith(".Application", StringComparison.Ordinal);

        internal bool IsInfrastructure => !IsTest && Name.IndexOf(".Infrastructure", StringComparison.Ordinal) >= 0;

        internal bool IsLayer => IsContracts || IsDomain || IsApplication || IsInfrastructure;

        /// <summary>Any project in a stack that is not a layer: an API, a worker.</summary>
        internal bool IsHost => Location == ProjectLocation.Stack && !IsLayer;

        /// <summary>The one Contracts every project may reference.</summary>
        internal bool IsSharedContracts => Location == ProjectLocation.Shared && IsContracts;

        internal bool IsSharedLibrary => Location == ProjectLocation.Shared && !IsContracts;

        /// <summary>
        /// The stack's directory relative to <c>src/</c>, such as <c>Core</c> or
        /// <c>Modules/Billing</c>, or <see langword="null"/> outside a stack.
        /// </summary>
        internal string Stack => Location == ProjectLocation.Stack
            ? RelativeDirectory.Substring(0, RelativeDirectory.LastIndexOf('/'))
            : null;

        /// <summary>The project's own directory, the last segment of <see cref="RelativeDirectory"/>.</summary>
        internal string DirectoryName => RelativeDirectory.Split('/').Last();

        /// <summary>
        /// What the name has to start with under <c>dotnet.layout</c>: the solution
        /// name, then every grouping directory between <c>src/</c> and the project.
        /// </summary>
        internal string NamePrefix(string solutionName)
        {
            var segments = RelativeDirectory.Split('/');
            var grouping = segments.Take(segments.Length - 1);
            return string.Join(".", new[] { solutionName }.Concat(grouping)) + ".";
        }

        /// <summary>
        /// The name of the project a test project is named after under
        /// <c>dotnet.tests</c>, or <see langword="null"/> when the name carries
        /// neither <c>.Tests.Unit</c> nor <c>.Tests.Integration</c>.
        /// </summary>
        internal string ProjectUnderTest()
        {
            var suffixes = new[] { ".Tests.Unit", ".Tests.Integration" };
            var suffix = suffixes.FirstOrDefault(candidate => Name.EndsWith(candidate, StringComparison.Ordinal));
            return suffix == null ? null : Name.Substring(0, Name.Length - suffix.Length);
        }
    }
}
