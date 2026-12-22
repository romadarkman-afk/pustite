# Рубка, вода и дневное поведение жителей

На опубликованной beta.10 прогнал рубку и работу с водой через игровые действия на мельнице. Снял четыре фазы каждого цикла. [Кадры beta.10](qa/20261221-interactions-beta10/current-work.jpg).

- **Топор.** В серии Дениса Касози видны отдельные положения рук и корпуса. На кадрах игры топор следует за одной кистью, а плечо, рукав и часть корпуса поворачиваются внутри одной сетки. Замах и контакт перестраивают силуэт. Для новой анимации нужны отдельные позы с двумя руками на одном топорище, переносом веса и постоянными пропорциями. [Фото Дениса Касози, кадр 02](https://commons.wikimedia.org/wiki/File:Chopping_firewood_using_an_axe_02.jpg), [кадр 18](https://commons.wikimedia.org/wiki/File:Chopping_firewood_using_an_axe_18.jpg), [кадр STIHL](https://www.stihl.com.au/en/work-technique-power-tool-maintenance/garden-guides-and-projects/how-to-chop-firewood-with-an-axe).
- **Вода.** Историческая фотография показывает кисти на верёвке, а ведро движется вслед за ней. На мельнице герой держит отдельное ведро и покачивает его рядом с точкой забора воды. Нужны видимый контакт с источником, подъём, перенос и постановка ведра. Положение героя сверять с конкретной точкой воды на карте. [Фото у колодца](https://texashistory.unt.edu/ark:/67531/metadc487769/).
- **Остальные взаимодействия.** Проверять отдельно начало действия, контакт с предметом, завершение и уход. Для масла проверять горлышко у фонаря. Для рыбалки проверять кисть, удилище и леску. Для порога проверять руку у двери и переход через неё. Принять по видео героя и бота на обычном масштабе, включая работу с обеих сторон там, где она доступна.

## Днём в игре с ботами

В beta.10 фоновые визиты ограничены одним на первую и одним на вторую половину дня. Если возле собеседника, колодца или укрытия нет свободного места, житель пропускает прогулку. В одном живом прогоне на мельнице Кира простояла 77 игровых секунд. Мелкие жесты на месте в этот замер не входят.

Изменил расписание визитов. После паузы житель снова может пойти к другому жителю или укрытию. Если рядом с целью места нет, ищет свободную точку по соседству. В один момент действуют максимум две фоновые прогулки. У каждой остаётся проверка маршрута и времени до работы.

Повторил три одинаковых снимка первого дня до и после правки. Сравнил первые 79 игровых секунд. Время в таблице округлено до целой секунды.

| Карта | Самая долгая неподвижность одного жителя, до и после | Время без движения и работы ботов в кадре, до и после |
|---|---|---|
| Мельница | 64 → 25 с | 23 → 21 с |
| Монастырь | 45 → 45 с | 12 → 12 с |
| Перрон | 66 → 39 с | 21 → 19 с |

Во всех запусках завершились 6 из 6 запланированных работ. На перроне суммарное время без активности по всей карте выросло примерно с 13 до 16 секунд. В кадре оно сократилось. На монастыре самый долгий простой остался, хотя у остальных жителей паузы стали короче. Логи и кадры исходных циклов в `build/interaction-review-beta10/`. Результаты переделки рабочих поз ниже. Проверка на физическом Android остаётся открытой.


## Рубка и набор воды после переделки

Рубку и набор воды перевёл на отдельные части фигуры. Плечи, предплечья и верх корпуса поворачиваются как цельные детали. Подошвы сохраняют опору. При рубке обе кисти держат топорище, замах виден над головой, лезвие касается полена. Герой убирает фонарь на время работы двумя руками. У источника руки тянут верёвку, затем держат дужку и опускают ведро на скамью. Рабочие точки у дров и воды проверяют, виден ли корпус рядом с постройкой.

[Рубка до и после, герой и Тимур](qa/20261221-work-motion/wood-before-after.mp4) · [Набор воды до и после, герой и Лида](qa/20261221-work-motion/water-before-after.mp4). [Кадр рубки](qa/20261221-work-motion/wood-comparison.jpg) · [Кадр набора воды](qa/20261221-work-motion/water-comparison.jpg).

Обе записи сняты в Godot 4.6 на Мельничном дворе из одного снимка дня. Камера, рабочие точки и масштаб совпадают. В колонке «До» работает прежняя анимация с той же точкой для сравнения. Кадры скомпонованы без увеличения, 30 кадров в секунду, без звука. Герой начал работу обычной командой, Тимур и Лида по назначенному заданию. Все четыре работы завершились и засчитали порцию.

На 4 646 позах для 23 персонажей проверены длины рук, расстояния между точками корпуса, контакт кистей с предметами и постановка ведра. Замер у полена с обеих сторон в целевом тесте показал нулевую погрешность в точной фазе удара. В записанных кадрах рядом с моментом контакта расстояние от лезвия до полена меньше одной единицы карты. Остальные рабочие позы и проверка на телефоне остаются открытыми. Исходные кадры и логи лежат в `build/rig-work-beta11/`.

[Атлас рукавов и кистей](../game/assets/folk/realistic/items/work_sleeves.png) создан во встроенном генераторе изображений по исходному спрайту героя, с текстурами шерсти и кожи на прозрачном фоне. В игре части атласа накладываются отдельно, в цвете одежды персонажа.

<details>
<summary>Промпт для рабочего атласа</summary>

```text
Create an original production 2D game animation asset sheet, 4 separate isolated photoreal cloth/leather elements laid out far apart on a fully transparent background, single horizontal row, equal cell spacing, no ground, no text, no marks, no full figure. The reference is for material and period only: a late 19th-century village worker's coarse brown jacket and warm detailed photographic game sprite. Left cell a short rounded upper-arm coat sleeve section mostly brown wool with a sharply defined edge and no hand, vertically oriented from shoulder on top to elbow at bottom, thick but realistic. Second cell a fitted lower-arm coat sleeve section matching the first, elbow on top, narrow cuff at bottom, vertically oriented, sharply stitched cuff. Third cell a strong work-worn bare hand in side view with bent knuckles closed around a horizontal invisible handle, relaxed realistic subtly shaded brown skin, with only a tiny portion of wrist extending to the left, isolated. Fourth cell the same fist grip in a dark worn leather glove. Crisp hard photographic cutout edges and strong textile detail, rich midtone detail and matte material, photographed from a neutral game-sprite three-quarter side view. Preserve space around all four disconnected pieces so they can be independently cropped. No objects in the hands, no axe, no apparent motion blur, no gradients or halo in alpha around the cutouts.
```

</details>
