using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Xml.Linq;

namespace Architecture.Tests
{
    /// <summary>A project as the solution file places it.</summary>
    internal sealed class SolutionProject
    {
        /// <param name="path">The project file, relative to the solution, with <c>/</c> as separator.</param>
        /// <param name="folder">The solution folder, such as <c>/Core/</c>; empty at the solution root.</param>
        internal SolutionProject(string path, string folder)
        {
            Path = path;
            Folder = folder;
        }

        internal string Path { get; }

        internal string Folder { get; }

        /// <summary>
        /// The folder <c>dotnet.layout</c> puts the project in: the directories
        /// between <c>src/</c> and its project directory, so <c>src/Core/X/X.csproj</c>
        /// belongs in <c>/Core/</c> and a UI directly under <c>src/</c> at the root.
        /// <see langword="null"/> for a project outside <c>src/</c>, which
        /// <c>dotnet.layout</c> does not place.
        /// </summary>
        internal string ExpectedFolder
        {
            get
            {
                var segments = Path.Split('/');
                if (segments.Length < SolutionFile.MinSegmentsUnderSource || segments[0] != SolutionFile.SourceDirectory)
                {
                    return null;
                }

                // Between "src" and the project's own directory and file name.
                return SolutionFile.FolderOf(segments.Skip(1).Take(segments.Length - SolutionFile.MinSegmentsUnderSource));
            }
        }
    }

    /// <summary>
    /// The solution folders and project placements of a <c>.slnx</c> or a
    /// <c>.sln</c>, read as text. Nothing is loaded through MSBuild: the tests must
    /// not depend on what the machine has installed.
    /// </summary>
    internal sealed class SolutionFile
    {
        /// <summary>The directory every project lives under (<c>dotnet.layout</c>).</summary>
        internal const string SourceDirectory = "src";

        /// <summary><c>src/&lt;project&gt;/&lt;file&gt;</c> - the shortest path of a project under <c>src/</c>.</summary>
        internal const int MinSegmentsUnderSource = 3;

        /// <summary>The project type a <c>.sln</c> gives a solution folder.</summary>
        private const string SlnFolderType = "2150E333-8FDC-42A3-9474-1A3956D46DE8";

        private const string SlnxExtension = ".slnx";

        private const char FolderSeparator = '/';

        private static readonly Regex SlnProject = new Regex(
            @"^Project\(""\{(?<type>[^}]+)\}""\)\s*=\s*""(?<name>[^""]*)"",\s*""(?<path>[^""]*)"",\s*""\{(?<id>[^}]+)\}""",
            RegexOptions.Compiled);

        private static readonly Regex SlnNesting = new Regex(
            @"^\s*\{(?<child>[^}]+)\}\s*=\s*\{(?<parent>[^}]+)\}",
            RegexOptions.Compiled);

        private SolutionFile(IReadOnlyList<string> folders, IReadOnlyList<SolutionProject> projects)
        {
            Folders = folders;
            Projects = projects;
        }

        /// <summary>Every solution folder, as a path such as <c>/Modules/Echo/</c>.</summary>
        internal IReadOnlyList<string> Folders { get; }

        internal IReadOnlyList<SolutionProject> Projects { get; }

        internal static SolutionFile Read(string path)
        {
            return Path.GetExtension(path).Equals(SlnxExtension, StringComparison.OrdinalIgnoreCase)
                ? ReadSlnx(path)
                : ReadSln(path);
        }

        /// <summary>A folder path from its names, outermost first: <c>/Group/Stack/</c>, or empty for none.</summary>
        internal static string FolderOf(IEnumerable<string> names)
        {
            var joined = string.Join(FolderSeparator.ToString(), names);
            return joined.Length == 0 ? string.Empty : FolderSeparator + joined + FolderSeparator;
        }

        /// <summary><c>/Group/Stack/</c> and every folder above it: <c>/Group/</c>.</summary>
        internal static IEnumerable<string> FolderAndParents(string folder)
        {
            var names = folder.Split(new[] { FolderSeparator }, StringSplitOptions.RemoveEmptyEntries);
            for (var depth = names.Length; depth > 0; depth--)
            {
                yield return FolderOf(names.Take(depth));
            }
        }

        /// <summary>
        /// A <c>.slnx</c> names every folder by its full path, and a project sits
        /// inside the folder element it belongs to.
        /// </summary>
        private static SolutionFile ReadSlnx(string path)
        {
            var document = XDocument.Load(path);

            var folders = document.Descendants()
                .Where(node => node.Name.LocalName == "Folder")
                .Select(node => NormaliseFolder((string)node.Attribute("Name") ?? string.Empty))
                .ToList();

            var projects = document.Descendants()
                .Where(node => node.Name.LocalName == "Project")
                .Select(node => new SolutionProject(
                    NormalisePath((string)node.Attribute("Path") ?? string.Empty),
                    node.Parent != null && node.Parent.Name.LocalName == "Folder"
                        ? NormaliseFolder((string)node.Parent.Attribute("Name") ?? string.Empty)
                        : string.Empty))
                .ToList();

            return new SolutionFile(folders, projects);
        }

        /// <summary>
        /// A <c>.sln</c> lists folders as projects of the folder type, and nests
        /// projects and folders by id in its <c>NestedProjects</c> section.
        /// </summary>
        private static SolutionFile ReadSln(string path)
        {
            var lines = File.ReadAllLines(path);

            var entries = lines
                .Select(line => SlnProject.Match(line))
                .Where(match => match.Success)
                .Select(match => new SlnEntry(
                    match.Groups["id"].Value.ToUpperInvariant(),
                    match.Groups["name"].Value,
                    match.Groups["path"].Value,
                    match.Groups["type"].Value.Equals(SlnFolderType, StringComparison.OrdinalIgnoreCase)))
                .ToList();

            var parents = NestedProjects(lines);
            var folderNames = entries.Where(entry => entry.IsFolder).ToDictionary(entry => entry.Id, entry => entry.Name);

            var folders = entries
                .Where(entry => entry.IsFolder)
                .Select(entry => FolderOf(EnclosingNames(entry.Id, parents, folderNames).Concat(new[] { entry.Name })))
                .ToList();

            var projects = entries
                .Where(entry => !entry.IsFolder)
                .Select(entry => new SolutionProject(
                    NormalisePath(entry.Path),
                    FolderOf(EnclosingNames(entry.Id, parents, folderNames))))
                .ToList();

            return new SolutionFile(folders, projects);
        }

        /// <summary>The names of the folders an entry is nested in, outermost first.</summary>
        private static List<string> EnclosingNames(
            string id,
            IReadOnlyDictionary<string, string> parents,
            IReadOnlyDictionary<string, string> folderNames)
        {
            var names = new List<string>();
            var current = id;
            string parent;
            string name;
            while (parents.TryGetValue(current, out parent) && folderNames.TryGetValue(parent, out name))
            {
                names.Insert(0, name);
                current = parent;
            }

            return names;
        }

        private static Dictionary<string, string> NestedProjects(string[] lines)
        {
            var parents = new Dictionary<string, string>(StringComparer.Ordinal);
            var inSection = false;
            foreach (var line in lines)
            {
                var trimmed = line.Trim();
                if (trimmed.StartsWith("GlobalSection(NestedProjects)", StringComparison.Ordinal))
                {
                    inSection = true;
                    continue;
                }

                if (inSection && trimmed == "EndGlobalSection")
                {
                    break;
                }

                var match = inSection ? SlnNesting.Match(line) : Match.Empty;
                if (match.Success)
                {
                    parents[match.Groups["child"].Value.ToUpperInvariant()] = match.Groups["parent"].Value.ToUpperInvariant();
                }
            }

            return parents;
        }

        private static string NormaliseFolder(string name)
        {
            return FolderOf(name.Replace('\\', FolderSeparator)
                .Split(new[] { FolderSeparator }, StringSplitOptions.RemoveEmptyEntries));
        }

        private static string NormalisePath(string path)
        {
            return path.Replace('\\', FolderSeparator);
        }

        /// <summary>One <c>Project</c> line of a <c>.sln</c>: a project or a folder.</summary>
        private sealed class SlnEntry
        {
            internal SlnEntry(string id, string name, string path, bool isFolder)
            {
                Id = id;
                Name = name;
                Path = path;
                IsFolder = isFolder;
            }

            internal string Id { get; }

            internal string Name { get; }

            internal string Path { get; }

            internal bool IsFolder { get; }
        }
    }
}
