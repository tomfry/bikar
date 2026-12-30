"""Every rock, plant and country thing of Bikar's base: python3 Tools/models/gen/plants_rocks.py
Writes Content/Base/models/rocks, country, and the low plants in trees-and-plants (the trees are other scripts')."""
import plants_rocks_country, plants_rocks_far, plants_rocks_plants, plants_rocks_rocks

if __name__ == '__main__':
    counts = {}
    for part in (plants_rocks_rocks, plants_rocks_country, plants_rocks_plants, plants_rocks_far): counts.update(part.main())
    print(len(counts), 'files')
