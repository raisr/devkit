namespace Architecture.Tests;

/// <summary>
/// The directory layout of <c>dotnet.layout</c>: the solution in the root, the
/// layers in stacks, every UI directly under <c>src/</c> - .NET or not - and the reserved
/// directories holding only what they are reserved for.
/// </summary>
public sealed class LayoutTests
{
    /// <summary>The SDK's name after the solution name (<c>dotnet.layout</c>).</summary>
    private const string SdkSuffix = ".Sdk";

    /// <summary>The app host's name after the solution name (<c>dotnet-core.aspire</c>).</summary>
    private const string AppHostSuffix = ".Aspire.AppHost";

    public sealed class Solution
    {
        [Fact]
        public void Lies_In_The_Repository_Root()
        {
            var inRoot = SolutionTree.SolutionFiles(SolutionTree.Root, SearchOption.TopDirectoryOnly);

            Assert.NotEmpty(inRoot);
        }

        [Fact]
        public void Has_No_Copy_Under_Src()
        {
            var underSource = SolutionTree.SolutionFiles(SolutionTree.Source, SearchOption.AllDirectories)
                .Select(path => Path.GetRelativePath(SolutionTree.Root, path))
                .ToList();

            Assert.Empty(underSource);
        }

        /// <summary>
        /// <c>src/</c> itself has no folder: <c>src/Core/X/</c> belongs in
        /// <c>/Core/</c>, not <c>/src/Core/</c>, and a UI directly under
        /// <c>src/</c> sits at the solution root.
        /// </summary>
        [Fact]
        public void Places_Every_Project_In_The_Folder_Named_After_Its_Directories()
        {
            var solution = SolutionTree.RootSolution(Assert.Single(SolutionTree.SolutionNames()));

            var offenders = solution.Projects
                .Where(project => project.ExpectedFolder is { } expected && project.Folder != expected)
                .Select(project => $"{Path.GetFileNameWithoutExtension(project.Path)} in {Shown(project.Folder)}, expected {Shown(project.ExpectedFolder!)}")
                .ToList();

            Assert.Empty(offenders);
        }

        /// <summary>
        /// A folder is allowed where a project needs it or one of the folders
        /// below it: <c>/Modules/</c> above <c>/Modules/Echo/</c>.
        /// </summary>
        [Fact]
        public void Has_No_Folder_That_Is_Not_A_Directory_Under_Src()
        {
            var solution = SolutionTree.RootSolution(Assert.Single(SolutionTree.SolutionNames()));

            var needed = solution.Projects
                .Select(project => project.ExpectedFolder)
                .OfType<string>()
                .SelectMany(SolutionFile.FolderAndParents)
                .ToHashSet(StringComparer.Ordinal);

            var offenders = solution.Folders
                .Where(folder => !needed.Contains(folder))
                .ToList();

            Assert.Empty(offenders);
        }

        private static string Shown(string folder)
        {
            return folder.Length == 0 ? "the solution root" : folder;
        }
    }

    public sealed class Projects
    {
        [Fact]
        public void Lie_In_A_Stack_A_Reserved_Directory_Or_Directly_Under_Src()
        {
            var offenders = SolutionTree.Projects
                .Where(project => project.Location == ProjectLocation.Elsewhere)
                .Select(project => $"src/{project.RelativeDirectory}")
                .ToList();

            Assert.Empty(offenders);
        }

        /// <summary>
        /// Shared.Contracts is the one layer-named project outside a stack. A
        /// Domain or Application in <c>src/Shared/</c> fails here.
        /// </summary>
        [Fact]
        public void Put_Every_Layer_In_A_Stack()
        {
            var offenders = SolutionTree.Projects
                .Where(project => project.IsLayer && project.Location != ProjectLocation.Stack && !project.IsSharedContracts)
                .Select(project => $"src/{project.RelativeDirectory}")
                .ToList();

            Assert.Empty(offenders);
        }

        [Fact]
        public void Carry_The_Name_Of_Their_Directory()
        {
            var offenders = SolutionTree.Projects
                .Where(project => project.Name != project.DirectoryName)
                .Select(project => $"src/{project.RelativeDirectory}: {project.Name}")
                .ToList();

            Assert.Empty(offenders);
        }

        /// <summary>
        /// <c>src/Tests/</c> is left out: it is not a name segment, and a test
        /// project is named after the project under test (<c>dotnet.tests</c>).
        /// A stack's single host and the SDK carry the prefix without an own
        /// name, such as <c>&lt;Name&gt;.Sdk</c>.
        /// </summary>
        [Fact]
        public void Are_Named_After_The_Solution_And_Their_Grouping_Directories()
        {
            var solution = Assert.Single(SolutionTree.SolutionNames());

            var offenders = SolutionTree.Projects
                .Where(project => project.Location != ProjectLocation.Tests)
                .Where(project => !project.Name.StartsWith(project.NamePrefix(solution), StringComparison.Ordinal))
                .Where(project => !(project.Location is ProjectLocation.Stack or ProjectLocation.Sdk
                    && project.Name == project.NamePrefix(solution).TrimEnd('.')))
                .Select(project => $"{project.Name}, expected {project.NamePrefix(solution)}*")
                .ToList();

            Assert.Empty(offenders);
        }

        /// <summary>
        /// <c>dotnet.tests</c>: a test project is named after exactly one
        /// production project, plus <c>.Tests.Unit</c> or <c>.Tests.Integration</c>.
        /// <c>Architecture.Tests</c> is the one solution-wide exception, and
        /// <c>&lt;Name&gt;.Testing</c> the one test library.
        /// </summary>
        [Fact]
        public void Under_Tests_Are_Named_After_A_Production_Project()
        {
            var solution = Assert.Single(SolutionTree.SolutionNames());

            var production = SolutionTree.Projects
                .Where(project => project.Location != ProjectLocation.Tests)
                .Select(project => project.Name)
                .ToHashSet(StringComparer.Ordinal);

            var offenders = SolutionTree.Projects
                .Where(project => project.Location == ProjectLocation.Tests && project.Name != "Architecture.Tests")
                .Where(project => project.Name != solution + ProjectFile.TestLibrarySuffix)
                .Where(project => project.ProjectUnderTest() is not { } underTest || !production.Contains(underTest))
                .Select(project => project.Name)
                .ToList();

            Assert.Empty(offenders);
        }
    }

    public sealed class Stacks
    {
        /// <summary>
        /// A host named after its stack, without a suffix, stands for a stack
        /// without business rules. Once layers grow next to it, it takes one.
        /// </summary>
        [Fact]
        public void Keep_A_Host_Without_Suffix_Alone()
        {
            var solution = Assert.Single(SolutionTree.SolutionNames());

            var offenders = SolutionTree.Projects
                .Where(project => project.IsHost && project.Name == project.NamePrefix(solution).TrimEnd('.'))
                .Where(host => SolutionTree.Projects.Any(other => other.Stack == host.Stack && other.Name != host.Name))
                .Select(host => host.Name)
                .ToList();

            Assert.Empty(offenders);
        }
    }

    public sealed class Ui
    {
        /// <summary>
        /// A UI that is not .NET is recognised by its <c>package.json</c>, and it
        /// lies directly under <c>src/</c> like any other UI. One deeper inside
        /// that UI's directory, such as a workspace package, is part of it; one
        /// in a stack or a reserved directory fails here.
        /// </summary>
        [Fact]
        public void Not_Built_With_DotNet_Lies_Directly_Under_Src_Named_After_The_Solution()
        {
            var solution = Assert.Single(SolutionTree.SolutionNames());

            var offenders = SolutionTree.NodeProjectDirectories
                .Where(directory => !directory.Split('/')[0].StartsWith(solution + ".", StringComparison.Ordinal))
                .Select(directory => $"src/{directory}, expected src/{solution}.*")
                .ToList();

            Assert.Empty(offenders);
        }
    }

    public sealed class Reserved
    {
        [Fact]
        public void Sdk_Holds_Only_The_Sdk()
        {
            var solution = Assert.Single(SolutionTree.SolutionNames());

            var offenders = SolutionTree.Projects
                .Where(project => project.Location == ProjectLocation.Sdk && project.Name != solution + SdkSuffix)
                .Select(project => $"{project.Name}, expected {solution}{SdkSuffix}")
                .ToList();

            Assert.Empty(offenders);
        }

        /// <summary>
        /// <c>dotnet.tests</c> allows one library of helpers next to the test
        /// projects. A second one is the per-layer split it rules out.
        /// </summary>
        [Fact]
        public void Tests_Hold_At_Most_One_Test_Library()
        {
            var libraries = SolutionTree.Projects
                .Where(project => project.IsTestLibrary)
                .Select(project => project.Name)
                .ToList();

            Assert.True(libraries.Count <= 1, $"More than one test library: {string.Join(", ", libraries)}");
        }

        [Fact]
        public void Aspire_Holds_Only_The_App_Host()
        {
            var solution = Assert.Single(SolutionTree.SolutionNames());

            var offenders = SolutionTree.Projects
                .Where(project => project.Location == ProjectLocation.Aspire && project.Name != solution + AppHostSuffix)
                .Select(project => $"{project.Name}, expected {solution}{AppHostSuffix}")
                .ToList();

            Assert.Empty(offenders);
        }
    }
}
