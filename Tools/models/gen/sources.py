"""The models some of these scripts start from, kept in source/<folder>/<name>.obj.gz."""
import gzip, os

SOURCE = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'source')


def text(folder, name):
    """A source model's OBJ text."""
    with gzip.open(os.path.join(SOURCE, folder, name + '.obj.gz'), 'rt') as f: return f.read()
